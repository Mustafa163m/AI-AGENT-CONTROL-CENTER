import json,sqlite3,uuid
from pathlib import Path
from .models import now

class Store:
    def __init__(self,path):
        self.path=path
        Path(path).parent.mkdir(parents=True,exist_ok=True)
        with self.db() as c:
            c.execute("""CREATE TABLE IF NOT EXISTS tasks(
                id TEXT PRIMARY KEY,title TEXT,prompt TEXT,status TEXT,result TEXT,error TEXT,
                created_at TEXT,updated_at TEXT,assigned TEXT,max_steps INTEGER NOT NULL DEFAULT 8)""")
            columns={row["name"] for row in c.execute("PRAGMA table_info(tasks)")}
            if "max_steps" not in columns:
                c.execute("ALTER TABLE tasks ADD COLUMN max_steps INTEGER NOT NULL DEFAULT 8")
            c.execute("CREATE TABLE IF NOT EXISTS events(id INTEGER PRIMARY KEY,task_id TEXT,at TEXT,kind TEXT,detail TEXT)")
            c.execute("""CREATE TABLE IF NOT EXISTS users(
                id TEXT PRIMARY KEY,email TEXT NOT NULL UNIQUE,password_salt TEXT NOT NULL,
                password_hash TEXT NOT NULL,created_at TEXT NOT NULL)""")
            c.execute("""CREATE TABLE IF NOT EXISTS sessions(
                token_hash TEXT PRIMARY KEY,user_id TEXT NOT NULL,created_at TEXT NOT NULL,
                expires_at TEXT NOT NULL,
                FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE)""")
            c.execute("CREATE TABLE IF NOT EXISTS auth_attempts(ip TEXT NOT NULL,attempted_at TEXT NOT NULL)")
            c.execute("""CREATE TABLE IF NOT EXISTS task_steps(
                id TEXT PRIMARY KEY, task_id TEXT NOT NULL, ordinal INTEGER NOT NULL,
                agent_id TEXT NOT NULL, role TEXT NOT NULL, instruction TEXT NOT NULL,
                tool TEXT NOT NULL, status TEXT NOT NULL, result TEXT, error TEXT,
                started_at TEXT, completed_at TEXT,
                FOREIGN KEY(task_id) REFERENCES tasks(id) ON DELETE CASCADE,
                UNIQUE(task_id, ordinal))""")

    def db(self):
        c=sqlite3.connect(self.path,timeout=30)
        c.row_factory=sqlite3.Row
        return c

    def event(self,tid,kind,detail):
        with self.db() as c:
            c.execute("INSERT INTO events(task_id,at,kind,detail) VALUES(?,?,?,?)",(tid,now(),kind,detail[:4000]))

    def create(self,prompt,title,assigned,max_steps=8):
        tid=str(uuid.uuid4()); stamp=now()
        with self.db() as c:
            c.execute("""INSERT INTO tasks(id,title,prompt,status,result,error,created_at,updated_at,assigned,max_steps)
                         VALUES(?,?,?,?,?,?,?,?,?,?)""",
                      (tid,title,prompt,"queued",None,None,stamp,stamp,json.dumps(assigned),max(1,min(20,int(max_steps)))))
        self.event(tid,"queued","Task accepted.")
        return self.get(tid)

    def update(self,tid,**kw):
        allowed={"status","result","error"}
        values={k:v for k,v in kw.items() if k in allowed}
        if not values:return
        values["updated_at"]=now()
        clause=", ".join(f"{k}=?" for k in values)
        with self.db() as c:
            c.execute(f"UPDATE tasks SET {clause} WHERE id=?",(*values.values(),tid))

    def get(self,tid):
        with self.db() as c:r=c.execute("SELECT * FROM tasks WHERE id=?",(tid,)).fetchone()
        if not r:return None
        d=dict(r);d["assigned_agents"]=json.loads(d.pop("assigned") or "[]")
        return d

    def list(self,n=50):
        with self.db() as c:rows=c.execute("SELECT * FROM tasks ORDER BY created_at DESC LIMIT ?",(n,)).fetchall()
        out=[]
        for r in rows:
            d=dict(r);d["assigned_agents"]=json.loads(d.pop("assigned") or "[]");out.append(d)
        return out

    def events(self,tid):
        with self.db() as c:
            return [dict(x) for x in c.execute("SELECT * FROM events WHERE task_id=? ORDER BY id",(tid,))]
    def create_step(self,tid,ordinal,agent_id,role,instruction,tool):
        step_id=str(uuid.uuid4())
        with self.db() as c:
            row=c.execute("SELECT COALESCE(MAX(ordinal),0)+1 FROM task_steps WHERE task_id=?",(tid,)).fetchone()
            next_ordinal=int(row[0])
            c.execute("""INSERT INTO task_steps(
                id,task_id,ordinal,agent_id,role,instruction,tool,status
            ) VALUES(?,?,?,?,?,?,?,?)""",
            (step_id,tid,next_ordinal,agent_id,role,str(instruction)[:6000],str(tool)[:120],"planned"))
        return step_id

    def interrupt_unfinished_steps(self,tid):
        with self.db() as c:
            c.execute("""UPDATE task_steps SET status='interrupted', completed_at=?
                         WHERE task_id=? AND status IN ('planned','running')""",(now(),tid))

    def update_step(self,step_id,**kw):
        allowed={"status","result","error","started_at","completed_at"}
        values={k:v for k,v in kw.items() if k in allowed}
        if not values:return
        clause=", ".join(f"{key}=?" for key in values)
        with self.db() as c:
            c.execute(f"UPDATE task_steps SET {clause} WHERE id=?",(*values.values(),step_id))

    def steps(self,tid):
        with self.db() as c:
            rows=c.execute("SELECT * FROM task_steps WHERE task_id=? ORDER BY ordinal",(tid,)).fetchall()
        return [dict(row) for row in rows]

    def create_user(self,email,salt,password_hash):
        user_id=str(uuid.uuid4())
        with self.db() as c:
            c.execute(
                "INSERT INTO users(id,email,password_salt,password_hash,created_at) VALUES(?,?,?,?,?)",
                (user_id,email,salt,password_hash,now())
            )
        return {"id":user_id,"email":email}

    def user_by_email(self,email):
        with self.db() as c:
            row=c.execute("SELECT id,email,password_salt,password_hash,created_at FROM users WHERE email=?",(email,)).fetchone()
        return dict(row) if row else None

    def create_session(self,token_hash,user_id,expires_at):
        with self.db() as c:
            c.execute("INSERT INTO sessions(token_hash,user_id,created_at,expires_at) VALUES(?,?,?,?)",
                      (token_hash,user_id,now(),expires_at))

    def session_user(self,token_hash):
        with self.db() as c:
            row=c.execute("""SELECT users.id,users.email,sessions.expires_at
                FROM sessions JOIN users ON users.id=sessions.user_id
                WHERE sessions.token_hash=? AND sessions.expires_at>?""",(token_hash,now())).fetchone()
        return dict(row) if row else None

    def revoke_session(self,token_hash):
        with self.db() as c:
            c.execute("DELETE FROM sessions WHERE token_hash=?",(token_hash,))

    def user_count(self):
        with self.db() as c:
            return int(c.execute("SELECT COUNT(*) FROM users").fetchone()[0])

    def auth_attempt_count(self,ip,since):
        with self.db() as c:
            c.execute("DELETE FROM auth_attempts WHERE attempted_at<?",(since,))
            return int(c.execute("SELECT COUNT(*) FROM auth_attempts WHERE ip=? AND attempted_at>=?",(ip,since)).fetchone()[0])

    def record_auth_attempt(self,ip):
        with self.db() as c:
            c.execute("INSERT INTO auth_attempts(ip,attempted_at) VALUES(?,?)",(ip,now()))

    def clear_auth_attempts(self,ip):
        with self.db() as c:
            c.execute("DELETE FROM auth_attempts WHERE ip=?",(ip,))
