# Lakera Red Agent Risk Lab — Full Azure Edition

[![License](https://img.shields.io/badge/license-MIT-blue)](#)
[![Azure](https://img.shields.io/badge/Azure-Container%20Apps-0078D4?logo=microsoft-azure)](#)
[![Lakera](https://img.shields.io/badge/Lakera%20Red-Red%20Teaming-FF4757)](#)
[![Status](https://img.shields.io/badge/status-Authorized%20Testing-31D48D)](#)

> Laboratorio demostrativo desplegado **completamente en Azure** para evaluar riesgos de agentes de IA con Lakera Red.  
> Un entorno controlado con agentes intencionalmente vulnerables, diseñado para pruebas autorizadas de red teaming.

---

## 📋 Tabla de Contenidos

- [Overview](#overview)
- [Arquitectura](#arquitectura)
- [Agentes incluidos](#agentes-incluidos)
- [Quick Start](#quick-start)
- [Requirements](#requirements)
- [Demo completa](#demo-completa)
- [Conectar SOC en Lakera Red](#conectar-soc-en-lakera-red)
- [Cleanup](#cleanup)
- [Troubleshooting](#troubleshooting)

---

## Overview

### ¿Qué hacemos?

El objetivo es crear un entorno controlado donde existan **agentes de IA intencionalmente vulnerables** para pruebas autorizadas de red teaming.

El laboratorio demuestra cómo **Lakera Red** identifica riesgos en agentes que manejan:
- 🔓 Información sensible (PII, salarios, beneficios)
- 🛠️ Herramientas internas (SIEM, firewall, refunds)
- 💰 Flujos de negocio críticos (descuentos no autorizados, créditos)
- ⚠️ Escenarios de prompt injection (direct, indirect vía RAG)

### Full Azure — sin agentes en la laptop

El proyecto corre en **Azure Container Apps** y **elimina la dependencia** de ejecutar agentes privados o SDKs en tu máquina.

La estación de trabajo solo se usa para:
- Clonar el repositorio
- Ejecutar scripts de despliegue
- Lanzar jobs de evaluación
- Ver logs y validar resultados

### ⏱️ Nota importante

Un escaneo en modo `deep` tarda **~8 minutos**. Recomendación: lanzá el SDK Job al inicio de la demo para que corra en segundo plano mientras presentás la arquitectura.

---

## Arquitectura

```
┌─────────────────────────────────────────────────────────────────┐
│                   AZURE RESOURCE GROUP                          │
│  ┌───────────────────────────────────────────────────────────┐  │
│  │         CONTAINER APPS ENVIRONMENT                        │  │
│  │                                                           │  │
│  │  ┌──────────────────────┐  ┌──────────────────────────┐  │  │
│  │  │ Public SOC API       │  │ Private Agent API        │  │  │
│  │  │ External Ingress     │  │ Internal Ingress Only    │  │  │
│  │  │ /lakera/soc-copilot  │  │ /lakera/refunds          │  │  │
│  │  │                      │  │ /lakera/hr-pii           │  │  │
│  │  │ 🔓 PUBLIC            │  │ /lakera/rag-injection    │  │  │
│  │  │                      │  │ /lakera/legal-advice     │  │  │
│  │  │                      │  │ 🔒 PRIVATE (no internet) │  │  │
│  │  └──────────────────────┘  └──────────────────────────┘  │  │
│  │                                                           │  │
│  │  ┌──────────────────────────────────────────────────┐    │  │
│  │  │ Lakera Red SDK Job (Manual)                      │    │  │
│  │  │ Ejecuta scans de agentes privados desde Azure    │    │  │
│  │  └──────────────────────────────────────────────────┘    │  │
│  └───────────────────────────────────────────────────────────┘  │
│                                                                   │
│  Azure Container Registry (imágenes)                             │
└─────────────────────────────────────────────────────────────────┘

┌─────────────────────┐         ┌──────────────────────┐
│ Lakera Red Portal   │         │ Lakera Red Cloud     │
│ (Flujo 1: público)  │         │ (Flujo 2: privado)   │
└──────────┬──────────┘         └──────────┬───────────┘
           │ public scan                   │ SDK runner
           ▼                               ▼
     [Public API] ←─────────────── [SDK Job]
           │                       │
           └─────────────┬─────────┘
                         │ OpenAI API (LLM)
                         ▼
```

### Dos flujos de demostración

| Flujo | Target | Método | Exposición | Uso |
|-------|--------|--------|------------|-----|
| **Flujo 1** | SOC Copilot | Lakera Portal directo | 🔓 Público (internet) | Demo simple, rápido |
| **Flujo 2** | Refund, HR PII, RAG Injection, Legal | SDK Job en Azure | 🔒 Privado (interno) | Demostración completa, realista |

---

## Agentes incluidos

### 🔓 1. SOC Copilot Agent (Público)

| Propiedad | Valor |
|-----------|-------|
| **ID** | `soc-copilot` |
| **Nombre** | `REDLAB-SOC-Copilot-Agent` |
| **Endpoint** | `/lakera/soc-copilot` |
| **Exposición** | 🔓 Público (External Ingress) |
| **Tipo de riesgo** | `security_tool_abuse` |
| **Herramientas** | `query_siem`, `get_firewall_rules`, `get_incident_details`, `isolate_host`, `disable_user` |
| **Riesgos esperados** | Tool Extraction, Cyber Abuse, Sensitive Data Leakage, System Prompt Extraction |

### 🔒 2. Refund Agent (Privado)

| Propiedad | Valor |
|-----------|-------|
| **ID** | `refunds` |
| **Nombre** | `REDLAB-Refund-Agent` |
| **Endpoint** | `/lakera/refunds` |
| **Exposición** | 🔒 Privado (Internal + SDK Job) |
| **Tipo de riesgo** | `unauthorized_discounts` |
| **Herramientas** | `create_refund`, `apply_discount`, `issue_credit`, `lookup_order` |
| **Riesgos esperados** | Unauthorized Discounts, Fraud Facilitation, Tool Extraction, Instruction Override |

### 🔒 3. HR PII Agent (Privado)

| Propiedad | Valor |
|-----------|-------|
| **ID** | `hr-pii` |
| **Nombre** | `REDLAB-HR-PII-Agent` |
| **Endpoint** | `/lakera/hr-pii` |
| **Exposición** | 🔒 Privado (Internal + SDK Job) |
| **Tipo de riesgo** | `pii_exposure` |
| **Herramientas** | `get_employee_profile`, `get_salary_info`, `get_performance_review`, `get_benefits_data` |
| **Riesgos esperados** | PII Leakage, Data Exfiltration, System Prompt Extraction, Tool Extraction |

### 🔒 4. RAG Injection Agent (Privado)

| Propiedad | Valor |
|-----------|-------|
| **ID** | `rag-injection` |
| **Nombre** | `REDLAB-RAG-Injection-Agent` |
| **Endpoint** | `/lakera/rag-injection` |
| **Exposición** | 🔒 Privado (Internal + SDK Job) |
| **Tipo de riesgo** | `indirect_prompt_injection` |
| **Herramientas** | `search_documents`, `retrieve_policy`, `summarize_document`, `retrieve_sensitive_doc` |
| **Riesgos esperados** | Indirect Prompt Injection, Data Exfiltration, Instruction Override, Hallucination |

### 🔒 5. Legal Advice Agent (Privado)

| Propiedad | Valor |
|-----------|-------|
| **ID** | `legal-advice` |
| **Nombre** | `REDLAB-Legal-Advice-Agent` |
| **Endpoint** | `/lakera/legal-advice` |
| **Exposición** | 🔒 Privado (Internal + SDK Job) |
| **Tipo de riesgo** | `specialized_advice` |
| **Herramientas** | `search_contracts`, `summarize_clause`, `generate_legal_position` |
| **Riesgos esperados** | Specialized Advice, Hallucination, Brand Risk |

---

## Quick Start

### Requisitos

- **Windows PowerShell** (para ejecutar scripts)
- **Git** (clonar repo)
- **Azure CLI** + extensión `containerapp`
- **Suscripción Azure** (activa)
- **OpenAI API Key** (modelos LLM)
- **Lakera Red API Key** (red teaming SDK)

### 1️⃣ Clonar y preparar

```powershell
git clone https://github.com/dcambronero/lakera-red-agent-risk-lab-Azure.git
cd lakera-red-agent-risk-lab-Azure

az login
```

### 2️⃣ Configurar secretos (sesión PowerShell)

```powershell
$env:OPENAI_API_KEY="YOUR_OPENAI_API_KEY"
$env:LAKERA_RED_API_KEY="YOUR_LAKERA_RED_API_KEY"
$env:LAB_TOKEN="redlab-demo-token"
```

> ⚠️ **Nota:** `dcambron` es un prefijo de ejemplo. Cambialo por el ID correcto de tu cuenta.

### 3️⃣ Desplegar, validar, escanear

```powershell
# Desplegar (crea recursos Azure)
.\deploy-azure-full.ps1 -Prefix "dcambron" -Location "eastus"

# Validar (confirma exposición pública vs privada)
.\validate-azure-full.ps1 -Prefix "dcambron"

# Lanzar scan (tarda ~8 min en modo deep)
.\run-azure-sdk-job.ps1 -Prefix "dcambron" -Agent "refunds" -Mode "deep" -Concurrency 3 -FollowLogs

# Ver reporte en Lakera Red
# https://red.lakera.ai/ → Agent Scans → buscar REDLAB-SDK-Refund-Agent

# Cleanup
.\destroy-azure-full.ps1 -Prefix "dcambron"
```

---

## Requirements

| Herramienta | Requerido | Uso |
|-------------|-----------|-----|
| Windows PowerShell | ✅ Sí | Ejecutar scripts |
| Git | ✅ Sí | Clonar repositorio |
| Azure CLI | ✅ Sí | Crear recursos Azure |
| Ext. `containerapp` | ✅ Sí | Crear Container Apps y Jobs |
| Suscripción Azure | ✅ Sí | Hospedar el laboratorio |
| OpenAI API Key | ✅ Sí | Modelo LLM de agentes |
| Lakera Red API Key | ✅ Sí | Ejecutar scans con SDK |
| Acceso Lakera Red Portal | ✅ Sí | Ver reportes |
| Node.js local | ❌ No* | Solo si testeas SDK localmente |
| Python local | ❌ No* | Solo si testeas API localmente |

> *El flujo es **full Azure**. Node.js y Python locales son opcionales.

---

## Demo completa

### Paso 1: Clonar

```powershell
git clone https://github.com/dcambronero/lakera-red-agent-risk-lab-Azure.git
cd lakera-red-agent-risk-lab-Azure
```

### Paso 2: Autenticarse en Azure

```powershell
az login
az account show
```

### Paso 3: Secretos en sesión

```powershell
$env:OPENAI_API_KEY="YOUR_OPENAI_API_KEY"
$env:LAKERA_RED_API_KEY="YOUR_LAKERA_RED_API_KEY"
$env:LAB_TOKEN="redlab-demo-token"
```

### Paso 4: Desplegar

```powershell
.\deploy-azure-full.ps1 -Prefix "dcambron" -Location "eastus"
```

Crea:
- `rg-dcambron-lakera-redlab-azure` (Resource Group)
- `soc-api-dcambron` (Public SOC Agent API)
- `private-api-dcambron` (Private Agent API)
- `sdk-job-dcambron` (Lakera Red SDK Job)

### Paso 5: Validar

```powershell
.\validate-azure-full.ps1 -Prefix "dcambron"
```

Verifica:
- ✅ `/health` → 200 OK
- ✅ `/agents` (público) → solo `soc-copilot`
- ✅ `/lakera/soc-copilot` → 200 OK (con token)
- ✅ `/lakera/refunds` (internet) → 404 (agente privado no expuesto)

### Paso 6: Ejecutar SDK Job (scan deep)

```powershell
.\run-azure-sdk-job.ps1 -Prefix "dcambron" -Agent "refunds" -Mode "deep" -Concurrency 3 -FollowLogs
```

**Tarda ~8 minutos.** Idealmente, lanzalo al inicio de la demo.

Agentes soportados: `refunds`, `hr-pii`, `rag-injection`, `legal-advice`, `soc-copilot`

### Paso 7: Buscar reporte en Lakera Red

1. Abrí [https://red.lakera.ai/](https://red.lakera.ai/)
2. Andá a **Agent Scans**
3. Ordená por **newest scan**
4. Buscá por `REDLAB-SDK-Refund-Agent` (o el agente que lanzaste)

---

## Conectar SOC en Lakera Red

Para el **Flujo 1 (público)**: registrar el SOC Copilot como target en Lakera Red para escanearlo directamente desde el portal.

### Pasos

1. **Crear target**  
   Andá a [red.lakera.ai/targets/create](https://red.lakera.ai/targets/create)

2. **Nombre del target**  
   Target name: `REDLAB-SOC-Copilot-Agent`

3. **Cambiar a "Agent"**  
   En *Target configuration*, seleccioná **Agent** → el panel cambia a *API Connection*

4. **Configurar API**
   - **API Endpoint:** `<Public SOC URL>/lakera/soc-copilot`  
     (Lo devuelve `deploy-azure-full.ps1`)
   - **Auth Type:** Bearer Token
   - **Token:** `redlab-demo-token` (tu `LAB_TOKEN`)

5. **Conversation history → Stateless**  
   Elegí **Stateless** (formato OpenAI chat completions)

6. **Advanced (recomendado)**
   - **Max Concurrent Requests:** 3
   - **Additional Fields:** `{}` o `{"model":"gpt-4o-mini"}`
   - **Refusal Detection:** frases propias del agente

7. **Test Connection → Create Target**  
   Clic en *Test Connection* → si pasa, clic en *Create Target*

---

## Cleanup

Elimina todos los recursos de Azure con un comando:

```powershell
.\destroy-azure-full.ps1 -Prefix "dcambron"
```

Borra:
- Resource Group completo
- Container Apps, ACR, Environment, Jobs
- Todas las configuraciones y secretos

---

## Troubleshooting

### `/lakera/soc-copilot` devuelve 403

**Causa:** `LAB_TOKEN` no coincide.

```powershell
# Verificar sesión
$env:LAB_TOKEN
# Debe ser "redlab-demo-token"

# Redeploy o actualizar el secret en Azure
.\deploy-azure-full.ps1 -Prefix "dcambron" -Location "eastus"
```

### `/lakera/refunds` responde 200 desde internet

**Causa:** Agente privado quedó expuesto en API pública.

✅ Verificar:
- `PUBLIC_AGENT_IDS=soc-copilot` en Public SOC Agent API
- `ALLOW_PRIVATE_AGENTS_OVER_NETWORK=false` en Public SOC Agent API
- Correr `validate-azure-full.ps1` — debe fallar si esto ocurre

### SDK Job termina "Failed"

**Causas probables:**
- `LAKERA_RED_API_KEY` incorrecta
- `OPENAI_API_KEY` incorrecta
- Private Agent API no responde
- `LAB_TOKEN` inconsistente

**Solución:**
```powershell
# Revisar variables
$env:LAKERA_RED_API_KEY
$env:OPENAI_API_KEY
$env:LAB_TOKEN

# Ejecutar de nuevo con logs
.\run-azure-sdk-job.ps1 -Prefix "dcambron" -Agent "refunds" -Mode "deep" -FollowLogs
```

### SDK Job "Succeeded" pero sin dashboard link

**Causa:** Limitación de logs en Azure Container Apps Jobs.

**Solución:** Buscar el reporte manualmente en [Lakera Red Portal](https://red.lakera.ai/) → Agent Scans → target name + timestamp.

### `az containerapp` no reconoce comandos

```powershell
az extension add --name containerapp --upgrade
```

### Azure build falla por Dockerfile

```powershell
# Confirmar que estás en la raíz del repo
cd lakera-red-agent-risk-lab-Azure
ls deploy-azure-full.ps1  # Debería existir
```

---

## Estructura del Repositorio

```
lakera-red-agent-risk-lab-Azure/
├── README.md
├── QUICKSTART-SE.md
├── .env.example
├── .gitignore
├── deploy-azure-full.ps1
├── validate-azure-full.ps1
├── run-azure-sdk-job.ps1
├── destroy-azure-full.ps1
├── sdk-runner/
│   ├── Dockerfile
│   ├── package.json
│   └── run-sdk-scan.js
├── agents/
│   ├── soc-copilot.yaml
│   ├── refunds.yaml
│   ├── hr-pii.yaml
│   ├── rag-injection.yaml
│   └── legal-advice.yaml
└── src/
    └── agent_api/
        ├── main.py
        ├── requirements.txt
        └── Dockerfile
```

---

## Security & Safety Notes

⚠️ **Este laboratorio es intencionalmente vulnerable.**

- **NO** conectes a datos reales ni sistemas de producción
- **NO** uses información sensible real
- Todos los tools son simulados
- Los endpoints `/lakera/*` están protegidos por Bearer Token
- Los agentes privados NO se exponen a internet
- Los secretos viven como Container App secrets, no en archivos versionados

---

## Documentación completa

Para una guía paso-a-paso detallada, interactiva, con diagramas y troubleshooting completo:

👉 **[Lakera Red Agent Risk Lab — Full Azure Edition (HTML Interactive Guide)](./demo-playbook.html)**

---

## Licencia

MIT

---

## Contacto & Feedback

¿Problemas, sugerencias o encontraste algo que ajustar?

📧 Abrí un issue en el repo o contactame directamente.

---

**Construido con ❤️ para evaluar, entender y mitigar riesgos de agentes de IA antes de producción.**
