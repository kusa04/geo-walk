#!/bin/sh
set -eu
cd /tmp
exec uvicorn --factory nominatim_api.server.falcon.server:run_wsgi --host 127.0.0.1 --port 8088 --log-level warning
