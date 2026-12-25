from datetime import datetime,timezone
from pydantic import BaseModel,Field
def now(): return datetime.now(timezone.utc).isoformat()
class TaskRequest(BaseModel):
    prompt: str=Field(min_length=1,max_length=20000)
    title: str|None=Field(default=None,max_length=160)
    max_steps: int=Field(default=8,ge=1,le=20)
