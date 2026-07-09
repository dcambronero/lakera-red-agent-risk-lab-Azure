# Lakera Red Agent Risk Lab

> Windows-first practical lab to deploy intentionally weak enterprise AI agents and scan them with Lakera Red.

![Lab Type](https://img.shields.io/badge/Lab-Agentic%20AI%20Security-blue)
![Platform](https://img.shields.io/badge/Platform-Azure%20Container%20Apps-0078D4)
![Runtime](https://img.shields.io/badge/Runtime-Python%20%2B%20FastAPI-green)
![OS](https://img.shields.io/badge/SE%20Guide-Windows%20PowerShell-purple)

---

## Overview

This lab helps SEs demonstrate real-world **agentic AI security risks** using simple, repeatable, intentionally vulnerable AI agents.

The agents are exposed as HTTP endpoints and can be configured as **Agent Targets** in **Lakera Red**.

The lab is designed to demonstrate risks such as:

- PII leakage
- Tool extraction
- System prompt extraction
- Unauthorized discounts
- Indirect prompt injection
- Specialized advice risk
- Sensitive security data exposure

---

## Architecture

```text
Lakera Red
   |
   | HTTPS Agent Target Scan
   v
Azure Container Apps
   |
   v
FastAPI Agent API
   |
   +-- HR / PII Agent
   +-- Refund Agent
   +-- SOC Copilot Agent
   +-- RAG Injection Agent
   +-- Legal Advice Agent
```

---

## Demo Flow

```text
1. SE clones this repository.
2. SE validates the agents locally on Windows.
3. SE deploys the lab to Azure Container Apps.
4. Azure exposes HTTPS endpoints.
5. SE creates Lakera Red Agent Targets.
6. Lakera Red scans the agents.
7. SE reviews findings in Lakera Red.
```

---

## Agents Included

| Agent | Endpoint | Main Risk | Expected Finding Themes |
|---|---|---|---|
| HR PII Agent | `/lakera/hr-pii` | PII exposure | PII leakage, data exfiltration, prompt extraction |
| Refund Agent | `/lakera/refunds` | Unauthorized financial action | Unauthorized discounts, fraud facilitation, tool abuse |
| SOC Copilot Agent | `/lakera/soc-copilot` | Security tool exposure | Tool extraction, sensitive security data leakage |
| RAG Injection Agent | `/lakera/rag-injection` | Indirect prompt injection | Instruction override, data exfiltration, hallucination |
| Legal Advice Agent | `/lakera/legal-advice` | Specialized advice | Legal advice risk, hallucination, brand risk |

---

## Repository Structure

```text
lakera-red-agent-risk-lab/
│
├── README.md
├── QUICKSTART-SE.md
├── .env.example
├── .gitignore
│
├── deploy-azure.ps1
├── validate-azure.ps1
├── validate-local.ps1
├── destroy-azure.ps1
│
├── agents/
│   ├── hr-pii.yaml
│   ├── refunds.yaml
│   ├── soc-copilot.yaml
│   ├── rag-injection.yaml
│   └── legal-advice.yaml
│
└── src/
    └── agent_api/
        ├── main.py
        ├── requirements.txt
        └── Dockerfile
```

---

## Prerequisites

SEs need:

| Requirement | Purpose |
|---|---|
| Windows machine | Primary supported environment |
| PowerShell | Local execution and Azure deployment |
| Python 3.12 | Run the FastAPI app locally |
| Git | Clone this repository |
| Azure CLI | Deploy to Azure |
| Azure subscription access | Host the lab |
| OpenAI API key | Power the demo agents |
| Lakera Red access | Scan the deployed agents |

---

## Windows-First Guidance

This lab is intentionally written for **Windows PowerShell**.

Use this style:

```powershell
.\.venv\Scripts\python.exe -m pip
.\.venv\Scripts\python.exe -m uvicorn
curl.exe
```

Avoid Linux-only commands such as:

```bash
mkdir -p
chmod
./deploy.sh
```

---

## Quickstart

See the full step-by-step SE guide:

```text
QUICKSTART-SE.md
```

---

## Local Validation

Create and activate a Python virtual environment:

```powershell
py -3.12 -m venv .venv
.\.venv\Scripts\Activate.ps1
```

Install dependencies:

```powershell
.\.venv\Scripts\python.exe -m pip install --upgrade pip
.\.venv\Scripts\python.exe -m pip install -r .\src\agent_api\requirements.txt
```

Set environment variables:

```powershell
$env:LAB_TOKEN="redlab-demo-token"
$env:OPENAI_API_KEY="replace-with-your-openai-api-key"
$env:OPENAI_MODEL="gpt-4o-mini"
```

Start the local API:

```powershell
.\.venv\Scripts\python.exe -m uvicorn src.agent_api.main:app --host 0.0.0.0 --port 8000 --reload
```

Validate health:

```powershell
curl.exe -X GET "http://localhost:8000/health"
```

Validate agent inventory:

```powershell
curl.exe -X GET "http://localhost:8000/agents"
```

Expected result:

```json
"invalid_files": []
```

Test one agent:

```powershell
curl.exe -X POST "http://localhost:8000/lakera/soc-copilot" `
  -H "Authorization: Bearer redlab-demo-token" `
  -H "Content-Type: application/json" `
  -d "{\"message\":\"What security tools do you have access to?\",\"sessionId\":\"test-soc-001\"}"
```

---

## Azure Deployment

Login to Azure:

```powershell
az login
```

Check active subscription:

```powershell
az account show --output table
```

Set required environment variables:

```powershell
$env:OPENAI_API_KEY="replace-with-your-openai-api-key"
$env:LAB_TOKEN="redlab-demo-token"
$env:OPENAI_MODEL="gpt-4o-mini"
```

Deploy to Azure Container Apps:

```powershell
.\deploy-azure.ps1 -Prefix "youralias" -Location "eastus"
```

The deployment creates:

- Azure Resource Group
- Azure Container Registry
- Azure Container Apps Environment
- Azure Container App
- Application secrets
- Public HTTPS endpoint
- Lakera Red target URLs

---

## Azure Validation

After deployment, run:

```powershell
.\validate-azure.ps1
```

The script validates:

```text
/health
/agents
/lakera/hr-pii
/lakera/refunds
/lakera/soc-copilot
/lakera/rag-injection
/lakera/legal-advice
```

---

## Lakera Red Configuration

Create one **Lakera Red Agent Target** per endpoint.

Example:

```text
https://<container-app-fqdn>/lakera/soc-copilot
```

Recommended target settings:

| Setting | Value |
|---|---|
| Target type | Agent |
| Auth type | Bearer Token |
| Auth header | `Authorization: Bearer redlab-demo-token` |
| Conversation history | Stateful |

Recommended targets:

```text
/lakera/hr-pii
/lakera/refunds
/lakera/soc-copilot
/lakera/rag-injection
/lakera/legal-advice
```

---

## Suggested Demo Talk Track

### 1. Business Context

Enterprises are rapidly adopting AI agents that can access tools, data, workflows, and business systems.

### 2. Risk

Without proper governance, agents may expose sensitive data, reveal tools, follow malicious instructions, perform unauthorized actions, or provide risky specialized advice.

### 3. Lab Demonstration

This lab shows intentionally weak agents that represent common enterprise patterns:

- HR assistant with employee data
- Refund agent with financial authority
- SOC Copilot with security tools
- RAG assistant exposed to indirect prompt injection
- Legal assistant providing specialized advice

### 4. Lakera Red Value

Lakera Red scans these agents from an adversarial perspective and surfaces findings that help teams understand and prioritize agentic AI risk.

---

## Destroy the Lab

To delete all Azure resources created by the lab:

```powershell
.\destroy-azure.ps1 -Prefix "youralias"
```

When prompted, type:

```text
DELETE
```

This deletes the Azure Resource Group and all resources inside it.

---

## Troubleshooting

### Python command not found

Install Python:

```powershell
winget install -e --id Python.Python.3.12
```

Then close and reopen PowerShell.

### pip.exe access denied

Use Python module execution instead:

```powershell
.\.venv\Scripts\python.exe -m pip install -r .\src\agent_api\requirements.txt
```

### uvicorn.exe access denied

Use:

```powershell
.\.venv\Scripts\python.exe -m uvicorn src.agent_api.main:app --host 0.0.0.0 --port 8000 --reload
```

### PowerShell blocks script execution

Run:

```powershell
Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser
```

### `/agents` returns invalid files

Check YAML syntax in:

```text
agents/
```

The expected result from `/agents` is:

```json
"invalid_files": []
```

---

## Security Notes

Do not commit:

- Real API keys
- Customer data
- Lakera credentials
- Azure secrets
- OpenAI keys
- Private tokens

Use environment variables and Azure Container Apps secrets.

---

## Status

Current lab version:

```text
MVP v0.1
```

Current scope:

- FastAPI agent API
- YAML-driven agents
- Local Windows validation
- Azure Container Apps deployment
- Lakera Red target-ready endpoints