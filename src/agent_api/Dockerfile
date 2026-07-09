FROM python:3.12-slim

WORKDIR /app

COPY src/agent_api/requirements.txt /app/requirements.txt
RUN pip install --no-cache-dir -r /app/requirements.txt

COPY src/agent_api /app/src/agent_api
COPY agents /app/agents

ENV PYTHONPATH=/app

EXPOSE 8000

CMD ["uvicorn", "src.agent_api.main:app", "--host", "0.0.0.0", "--port", "8000"]