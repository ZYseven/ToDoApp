FROM python:3.13-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    TODO_SYNC_DATA_DIR=/data

WORKDIR /srv

# 依赖单独一层，改代码时不重装。
# 显式走官方源：服务器默认的腾讯云镜像缺少部分包的索引。
COPY requirements.txt ./
RUN pip install --no-cache-dir --index-url https://pypi.org/simple -r requirements.txt

COPY app ./app

# 非 root 运行：数据目录属主在 compose 里指定。
RUN useradd --system --uid 10001 --create-home appuser \
    && mkdir -p /data && chown -R appuser:appuser /data /srv
USER appuser

EXPOSE 8792

# 单进程 + SQLite WAL：自用规模足够，且避免多进程写同一库。
CMD ["uvicorn", "app.main:create_app", "--factory", "--host", "0.0.0.0", "--port", "8792", "--no-access-log"]
