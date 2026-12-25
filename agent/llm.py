import httpx
from .config import settings
class LLM:
    async def ask(self,messages):
        if not settings.api_key: raise RuntimeError("OPENROUTER_API_KEY missing; configure local .env.")
        headers={"Authorization":"Bearer "+settings.api_key,"Content-Type":"application/json","X-Title":"Agent Control Center"}
        errors=[]
        async with httpx.AsyncClient(timeout=settings.timeout) as c:
            for model in dict.fromkeys([settings.model,*settings.fallbacks]):
                try:
                    r=await c.post(settings.base_url+"/chat/completions",headers=headers,json={"model":model,"messages":messages,"temperature":0.2})
                    r.raise_for_status(); return r.json()["choices"][0]["message"]["content"] or ""
                except Exception as e: errors.append(model+": "+str(e))
        raise RuntimeError("All model attempts failed: "+" | ".join(errors))
