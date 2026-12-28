#!/usr/bin/python3
"""Read a local CEF target over its loopback-only debugging socket."""
import asyncio
import json
import sys
import aiohttp

async def main():
    async with aiohttp.ClientSession(timeout=aiohttp.ClientTimeout(total=12)) as session:
        async with session.get('http://127.0.0.1:8080/json/list') as response:
            targets=await response.json()
        target=next((t for t in targets if t.get('title')=='SharedJSContext'),None)
        if target is None:
            print('Shared UI context not yet available')
            return
        async with session.ws_connect(target['webSocketDebuggerUrl'],receive_timeout=8) as ws:
            await ws.send_json({'id':1,'method':'Runtime.evaluate','params':{
                'expression':sys.argv[1], 'returnByValue':True,'awaitPromise':False}})
            async for msg in ws:
                data=json.loads(msg.data)
                if data.get('id')==1:
                    print(json.dumps(data.get('result'),ensure_ascii=False))
                    break

asyncio.run(main())
