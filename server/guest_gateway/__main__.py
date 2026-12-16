from aiohttp import web

from .app import create_app
from .config import Config


def main() -> None:
    config = Config.from_env()
    web.run_app(create_app(config=config), host=config.host, port=config.port, access_log_format='%a %t "%r" %s %b')


if __name__ == "__main__":
    main()