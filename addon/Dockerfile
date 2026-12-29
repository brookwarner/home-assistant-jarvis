FROM python:3.12-alpine

# Build deps in case any wheel needs compiling; tzdata for local-time conversion;
# git so the recent_changes tool can read the deployed code / HA config history.
RUN apk add --no-cache gcc musl-dev libffi-dev tzdata git \
    && addgroup -g 10001 -S jarvis \
    && adduser -u 10001 -S -G jarvis -h /home/jarvis jarvis \
    && git config --system --add safe.directory /config \
    && git config --system --add safe.directory /config/jarvis

WORKDIR /app
COPY requirements.txt /app/requirements.txt
RUN pip install --no-cache-dir -r /app/requirements.txt

COPY run.sh /app/run.sh
RUN chmod +x /app/run.sh

# Supervisor writes root-only options. The launcher drops privileges before
# loading any mounted code. Probe the same listener as the Supervisor watchdog.
HEALTHCHECK --interval=30s --timeout=5s --start-period=90s --retries=3 \
    CMD ["python", "-I", "-c", "import socket; socket.create_connection(('127.0.0.1', 8765), 3).close()"]

CMD [ "/app/run.sh" ]
