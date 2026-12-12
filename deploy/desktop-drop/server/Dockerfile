FROM python:3.12-alpine
RUN adduser -D -H -u 10001 drop && mkdir -p /data && chown drop:drop /data
COPY desktop_drop.py /app/desktop_drop.py
USER drop
ENV PYTHONUNBUFFERED=1 DROP_DATA_DIR=/data DROP_BIND=0.0.0.0 DROP_PUBLIC_PORT=52160 DROP_PULL_PORT=52161
HEALTHCHECK --interval=60s --timeout=5s CMD python3 -c "import urllib.request;urllib.request.urlopen('http://127.0.0.1:52160/healthz',timeout=4)"
CMD ["python3", "/app/desktop_drop.py"]
