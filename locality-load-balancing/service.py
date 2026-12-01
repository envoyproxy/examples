import logging
import os

from aiohttp import web

routes = web.RouteTableDef()

# The service is unhealthy while this file is there.
UNHEALTHY_PATH = "/tmp/unhealthy"


@routes.get("/")
async def get(request):
    if os.path.exists(UNHEALTHY_PATH):
        raise web.HTTPServiceUnavailable(reason="Unhealthy")
    return web.Response(text=f"Hello from {os.environ['HOST']}!\n")


if __name__ == "__main__":
    app = web.Application()
    logging.basicConfig(level=logging.DEBUG)
    app.add_routes(routes)
    web.run_app(app, host='0.0.0.0', port=8080)
