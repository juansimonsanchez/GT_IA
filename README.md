# 27401GT076 - Implantación de un Servidor de IA Local para los CCFF de Informática

Repositorio oficial del **Grupo de Trabajo 27401GT076** del departamento de Informática del **IES Celia Viñas** (Almería), en colaboración con el Centro del Profesorado (CEP) de Almería para el curso 2026/2027.

## Propósito del Proyecto

Desplegar, securizar y documentar una infraestructura de **Inteligencia Artificial local y autogestionada** en el centro educativo para los ciclos formativos de la familia de Informática y Comunicaciones (**SMR, ASIR, DAM, DAW**) y el **Curso de Especialización en Ciberseguridad**.

### ¿Por qué IA local en el centro?

* **Privacidad y RGPD:** Consultas, código y datos quedan confinados en la red local del centro.
* **Equidad y Sostenibilidad:** Acceso sin suscripciones de pago ni coste por token para todo el alumnado.
* **Perfil Técnico Profesional:** El alumnado pasa de ser usuario pasivo de un chatbot a desplegar servicios de inferencia y consumir APIs locales estandarizadas.

## Stack Tecnológico y Arquitectura

* **SO Host:** Linux (Ubuntu Server / Debian) con drivers NVIDIA y soporte CUDA (`12.6` / `12.8` / `13`).
* **Motores de Inferencia:** `Ollama`, `vLLM`, `SGLang`, `llama.cpp`, `LMDeploy` y `TensorRT-LLM`.
* **API Gateway:** [LiteLLM](https://github.com/BerriAI/litellm) (proxy único con claves por usuario, cuotas y métricas en el stack de producción).
* **Orquestación:** Docker y Docker Compose (`nvidia-container-toolkit`).
* **Interfaz de Usuario y RAG:** [Open WebUI](https://github.com/open-webui/open-webui) con `PostgreSQL`, `Qdrant` y embeddings locales `BAAI/bge-m3` acelerados en GPU mediante `llama.cpp`.
* **Búsqueda Web Privada:** `SearXNG` integrado en formato JSON con Open WebUI.
* **Integración en IDE:** Extensión [Continue](https://www.continue.dev/) en VS Code para chat y autocompletado local.
* **Modelos Evaluados:** Familias abiertas y multimodales (Gemma 4, Qwen 2.5 / 3 / 3.5 / 3.8, DeepSeek-Coder, GPT-OSS) en versiones cuantizadas (`AWQ 4-bit`, `GPTQ INT4`, `QAT W4A16`, `FP8`, `GGUF`).
* **APIs:** Interfaz compatible con el estándar OpenAI y descarga desde Hugging Face.

## Estructura del Repositorio

```text
├── docker/
│   ├── README.md                                  # Guía comparativa y despliegue de motores
│   ├── Ollama/                                    # Docker Compose: Ollama + warmup + Open WebUI
│   ├── vLLM/                                      # Docker Compose: vLLM (Qwen2.5-7B-AWQ) + Open WebUI
│   ├── sglang/                                    # Docker Compose: SGLang (Gemma 4 26B A4B) + Open WebUI
│   ├── SGlang-Llama/                              # Stack de producción completo (Gemma 4 12B diario / 26B --profile 26b)
│   │   ├── despliegue-stack-ia-produccion.md      # Guía de arquitectura con diagrama, despliegue, perfiles 12B/26B y benchmarks
│   │   ├── guia-basica-openwebui.md               # Manual de uso, administración, importación CSV, RAG, SearXNG y parámetros
│   │   ├── docker-compose.yml                     # Stack: SGLang (12B/26B), llama-coder, llama-embed, litellm, open-webui, postgres, qdrant y searxng
│   │   ├── litellm_config.yaml                    # Enrutado OpenAI-compatible para gemma-4-chat y qwen-coder-autocomplete
│   │   ├── init-db.sh                             # Inicialización de las bases de datos litellm y openwebui en PostgreSQL
│   │   ├── .env.example                           # Plantilla de variables de entorno y claves del stack
│   │   ├── searxng/
│   │   │   └── settings.yml                       # Configuración JSON sin rate limiter para Open WebUI
│   │   └── img/                                   # Diagrama, capturas de nvidia-smi / docker ps y guía de Open WebUI
│   │       ├── diagrama-despliegue-stack-ia.png
│   │       ├── servidor-nvidia-smi.png
│   │       ├── servidor-docker-ps.png
│   │       └── openwebui-*.png
│   ├── llama-cpp/                                 # Docker Compose: llama.cpp (autocompletado + Gemma 4) + Open WebUI
│   │   ├── docker-compose.yml
│   │   └── README.md
│   ├── LMDeploy/                                  # Docker Compose: LMDeploy (TurboMind) + Open WebUI
│   ├── tensorRT/                                  # Docker Compose: TensorRT-LLM + Open WebUI
│   │   ├── docker-compose.yaml
│   │   ├── extra-llm-api-config.yml
│   │   └── .env.example
│   ├── Gemma4-e4b-it/                             # Docker Compose: vLLM + Gemma 4 E4B (multimodal) + Open WebUI
│   └── Qwen2.5-7B/                                # Docker Compose: vLLM + Qwen2.5-VL-7B + Open WebUI
├── benchmark/
│   ├── benchmark.sh                               # Script de estrés universal para APIs OpenAI (TTFT, ITL, TPS)
│   ├── benchmark_ollama_modelos.sh                # Benchmark automatizado de los 16 prompts en Ollama
│   └── resultados/
│       ├── Benchmark y Evaluación de Modelos Locales de IA.md  # Batería de 16 prompts y respuestas de referencia
│       └── *.txt                                  # Salidas completas de las 12 pruebas de modelos en texto plano
├── docs/
│   ├── 01-introduccion-ia-local.md                # Fundamentos de IA generativa e infraestructura local
│   ├── 02-fase-pruebas-motores.md                 # Registro de pruebas de motores (unitarias y concurrencia)
│   ├── 03-instalacion-gestion-lmdeploy.md         # Instalación nativa y servicio systemd de LMDeploy (Blackwell)
│   ├── 04-informe-rendimiento-motores.md          # Informe comparativo: Ollama, vLLM, SGLang, LMDeploy y TRT-LLM
│   ├── 05-informe-rendimiento-ollama.md           # Rendimiento, prefill y contexto largo en Ollama (RTX 5060 Ti)
│   ├── 06-fase-pruebas-modelos.md                 # Guía y criterios de la fase de pruebas de modelos
│   ├── 07-informe-evaluacion-modelos.md           # Evaluación comparativa de 10 modelos sobre 16 prompts
│   ├── 08-ollama-portatil.md                      # Configuración Ollama portátil y comandos de operación
│   └── img/                                       # Imágenes y gráficas referenciadas desde docs/
├── .env.example                                   # Plantilla de variables de entorno comunes (HF_TOKEN)
├── .gitignore                                     # Excluye archivos .env con credenciales y respaldos .bak
└── README.md                                      # Este documento
```

## Documentación del Proyecto

### Documentos técnicos y de evaluación (`docs/`)

| Orden | Documento | Contenido |
| :---: | :--- | :--- |
| 01 | [Introducción a la IA Local](docs/01-introduccion-ia-local.md) | Conceptos clave de IA generativa, cuantización, hardware y software necesario. |
| 02 | [Fase de Pruebas de Motores](docs/02-fase-pruebas-motores.md) | Comandos, despliegue y resultados en bruto de las pruebas unitarias y de concurrencia. |
| 03 | [Instalación y Gestión de LMDeploy](docs/03-instalacion-gestion-lmdeploy.md) | Instalación nativa con PyTorch `cu128` (`sm_120` Blackwell), benchmarks y servicio `systemd`. |
| 04 | [Informe de Rendimiento de Motores](docs/04-informe-rendimiento-motores.md) | Comparativa de Ollama, vLLM, SGLang, LMDeploy y TRT-LLM (1 y 30 usuarios concurrentes). |
| 05 | [Informe de Rendimiento en Ollama](docs/05-informe-rendimiento-ollama.md) | Velocidad de generación, *prefill* y contexto largo (`gemma4:12b`, `gpt-oss:20b`, `deepseek-r1:14b`). |
| 06 | [Fase de Pruebas de Modelos](docs/06-fase-pruebas-modelos.md) | Metodología, selección por VRAM y categorías de modelos evaluados. |
| 07 | [Informe de Evaluación de Modelos](docs/07-informe-evaluacion-modelos.md) | Resultados globales, gráficas y auditoría individual de los 10 modelos evaluados en los 16 prompts. |
| 08 | [Ollama Portátil](docs/08-ollama-portatil.md) | Docker Compose con `ollama-warmup` y guía rápida de comandos de operación y monitorización. |

### Guías de despliegue y benchmarks

* **Motores en Docker:** [Guía de Despliegue en `docker/README.md`](docker/README.md) (resumen de puertos, rutas de modelos y ejecución).
* **Stack de producción completo:** [Despliegue de Stack IA en Producción (`docker/SGlang-Llama`)](docker/SGlang-Llama/despliegue-stack-ia-produccion.md) (diagrama de arquitectura, perfiles GPU `Gemma 4 12B` diario / `26B A4B` bajo `--profile 26b`, RAG en GPU con `llama-embed`, `LiteLLM`, `PostgreSQL`, `Qdrant`, `Open WebUI`, `SearXNG` y benchmarks de concurrencia).
* **Uso básico de Open WebUI:** [Guía de Uso Básico de Open WebUI (`docker/SGlang-Llama/guia-basica-openwebui.md`)](docker/SGlang-Llama/guia-basica-openwebui.md) (chat, panel de administración, importación CSV de usuarios, búsqueda web con SearXNG, colecciones RAG y ajuste de parámetros de modelos).
* **Despliegue `llama.cpp` + Continue:** [Guía `docker/llama-cpp/README.md`](docker/llama-cpp/README.md) (autocompletado y chat local desde VS Code).
* **Batería de prompts y referencia:** [Benchmark y Evaluación de Modelos Locales de IA](benchmark/resultados/Benchmark%20y%20Evaluaci%C3%B3n%20de%20Modelos%20Locales%20de%20IA.md) (16 prompts técnicos y didácticos evaluados; salidas individuales en `benchmark/resultados/*.txt`).

## Seguridad y Variables de Entorno

* Los archivos `.env` con credenciales reales (`HF_TOKEN`, contraseñas de PostgreSQL, claves de LiteLLM) **nunca se suben al repositorio** (excluidos en `.gitignore`).
* Usa las plantillas [`.env.example`](.env.example), [`docker/SGlang-Llama/.env.example`](docker/SGlang-Llama/.env.example) y [`docker/tensorRT/.env.example`](docker/tensorRT/.env.example) como punto de partida.

## Aplicación Didáctica en Ciclos Formativos

El siguiente paso del proyecto prevé incorporar prácticas guiadas de aula y un banco específico de prompts para cada ciclo:

| Ciclo | Enfoque Principal en el Aula |
| --- | --- |
| **SMR / ASIR** | Despliegue de contenedores, logs, monitorización de GPU/VRAM con `nvidia-smi`, servicios `systemd` y reglas de cortafuegos. |
| **DAM / DAW** | Consumo de la API local desde código (Python, Java, PHP), autocompletado en VS Code, optimización SQL y depuración sin conexión externa. |
| **Ciberseguridad** | Auditoría de código y logs, prompts estructurados y despliegue seguro en red local. |

* **Asesoría de Referencia:** Centro del Profesorado (CEP) de Almería.

## Licencias

* **Código fuente y scripts** (`docker-compose.yml`, scripts `.sh`, código de clientes): Licencia MIT.
* **Materiales educativos y documentación** (guías, informes, evaluaciones): Licencia Creative Commons Reconocimiento-CompartirIgual 4.0 Internacional (CC BY-SA 4.0).
