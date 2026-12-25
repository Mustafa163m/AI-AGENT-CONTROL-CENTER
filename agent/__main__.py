import uvicorn
from .config import settings
def main():uvicorn.run("agent.api:app",host=settings.host,port=settings.port)
if __name__=="__main__":main()
