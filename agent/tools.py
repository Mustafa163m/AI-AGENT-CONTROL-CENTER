import ipaddress,socket,httpx
from urllib.parse import urlparse
from .config import settings
def validate_public_url(url):
    p=urlparse(url)
    if p.scheme not in {"http","https"} or not p.hostname: raise ValueError("Only absolute HTTP(S) URLs are allowed.")
    if p.hostname in {"localhost","localhost.localdomain"} or p.hostname.endswith(".local"): raise ValueError("Local targets blocked.")
    try:
        for x in socket.getaddrinfo(p.hostname,None):
            if not ipaddress.ip_address(x[4][0]).is_global: raise ValueError("Private/reserved network blocked.")
    except socket.gaierror: pass
    return url
async def fetch_page(url):
    url=validate_public_url(url)
    async with httpx.AsyncClient(timeout=20,follow_redirects=False) as c:
        r=await c.get(url,headers={"User-Agent":"AgentControlCenter/0.1"}); r.raise_for_status()
        if len(r.content)>1_000_000: raise ValueError("Page too large.")
        return r.text[:settings.max_output]
async def search_web(query):
    if not settings.web_enabled or not settings.tavily_key:return "Web search disabled or TAVILY_API_KEY missing."
    async with httpx.AsyncClient(timeout=25) as c:
        r=await c.post("https://api.tavily.com/search",json={"api_key":settings.tavily_key,"query":query,"max_results":6})
        r.raise_for_status(); return str(r.json().get("results",[]))[:settings.max_output]
TOOLS={"web_search":search_web,"fetch_public_page":fetch_page}
