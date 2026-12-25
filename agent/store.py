import json,sqlite3,uuid
from pathlib import Path
from .models import now
class Store:
    def __init__(self,path):
        self.path=path; Path(path).parent.mkdir(parents=True,exist_ok=True)
        with self.db() as c:
            c.execute("CREATE TABLE IF NOT EXISTS tasks(id TEXT PRIMARY KEY,title TEXT,prompt TEXT,status TEXT,result TEXT,error TEXT,created_at TEXT,updated_at TEXT,assigned TEXT)")
            c.execute("CREATE TABLE IF NOT EXISTS events(id INTEGER PRIMARY KEY,task_id TEXT,at TEXT,kind TEXT,detail TEXT)")
    def db(self):
        c=sqlite3.connect(self.path,timeout=30); c.row_factory=sqlite3.Row; return c
    def event(self,tid,kind,detail):
        with self.db() as c: c.execute("INSERT INTO events(task_id,at,kind,detail) VALUES(?,?,?,?)",(tid,now(),kind,detail[:4000]))
    def create(self,prompt,title,assigned):
        tid=str(uuid.uuid4()); t=now()
        with self.db() as c: c.execute("INSERT INTO tasks VALUES(?,?,?,?,?,?,?,?,?)",(tid,title,prompt,"queued",None,None,t,t,json.dumps(assigned)))
        self.event(tid,"queued","Task accepted."); return self.get(tid)
    def update(self,tid,**kw):
        kw["updated_at"]=now()
        for k in ("status","result","error"):
            if k in kw:
                with self.db() as c: c.execute(f"UPDATE tasks SET {k}=?,updated_at=? WHERE id=?",(kw[k],kw["updated_at"],tid))
    def get(self,tid):
        with self.db() as c: r=c.execute("SELECT * FROM tasks WHERE id=?",(tid,)).fetchone()
        if not r:return None
        d=dict(r); d["assigned_agents"]=json.loads(d.pop("assigned") or "[]"); return d
    def list(self,n=50):
        with self.db() as c: rows=c.execute("SELECT * FROM tasks ORDER BY created_at DESC LIMIT ?",(n,)).fetchall()
        out=[]
        for r in rows:
            d=dict(r); d["assigned_agents"]=json.loads(d.pop("assigned") or "[]"); out.append(d)
        return out
    def events(self,tid):
        with self.db() as c:return [dict(x) for x in c.execute("SELECT * FROM events WHERE task_id=? ORDER BY id",(tid,))]
