# Guía de Despliegue en Producción: Stack IA Local (SGLang + llama.cpp + LiteLLM + Open WebUI + SearXNG)

Esta guía recoge la arquitectura completa, la configuración real verificada y los resultados de rendimiento para desplegar una infraestructura de IA local en un servidor **2 × Intel Xeon Bronze 3204 (12 núcleos @ 1,90 GHz), 470 GiB RAM útiles, PCIe 4.0, RTX 5070 Ti 16 GB** orientada a **20-40 desarrolladores** con soporte multimodal (texto + imágenes), autocompletado en VS Code, RAG acelerado en GPU 100 % *offline* y búsqueda web privada mediante **SearXNG**.

---

## Introducción y diagrama de arquitectura

![Diagrama de despliegue del stack IA local en producción](./img/diagrama-despliegue-stack-ia.png)

La infraestructura está diseñada para dar servicio a un equipo de **20 a 40 desarrolladores** de forma local (**100 % offline** para los modelos de IA), combinando chat multimodal (texto e imágenes), autocompletado en tiempo real en VS Code, RAG acelerado por GPU y búsqueda web privada.

Todo el despliegue corre sobre un único servidor anfitrión con **2 × Intel Xeon Bronze 3204 (12 núcleos físicos a 1,90 GHz)**, **470 GiB de RAM útil**, bus **PCIe 4.0** y una GPU **NVIDIA RTX 5070 Ti de 16 GB VRAM**.

A continuación, se detalla cada una de las 5 capas del diagrama y cómo se reparten los recursos del sistema:

### a. Capa de Clientes y Acceso

* **Desarrolladores y Usuarios (20–40):** Acceden a la infraestructura desde sus equipos mediante dos vías principales:
  * **Navegador Web (`HTTP :3000`):** Para interactuar con la interfaz de chat, subir documentos al sistema RAG y realizar búsquedas web.
  * **VS Code con la extensión Continue (`REST API :4000`):** Para autocompletado de código en línea (*Fill-in-the-Middle* / FIM), edición y chat integrado directamente en el editor.

### b. Capa de Acceso y Orquestación (CPU)

Esta capa gestiona la autenticación, las interfaces y el enrutamiento sin consumir memoria de la GPU:

* **`open-webui` (Puerto `3000 → 8080` interno):** Es la interfaz web de chat y el cliente RAG. Se ejecuta en CPU y se limita explícitamente a 6 hilos (`OMP_NUM_THREADS=6`, `MKL_NUM_THREADS=6`, `OPENBLAS_NUM_THREADS=6`) para operar dentro de un solo socket NUMA y evitar contención entre los dos procesadores Xeon. Consume ~669 MiB–1,54 GiB de RAM y tiene `HF_HUB_OFFLINE=1` para garantizar que no intente descargar modelos de internet.
* **`litellm` / `litellm-proxy` (Puerto `4000`):** Actúa como puerta de enlace API única compatible con el formato de OpenAI, operando con 4 *workers* en paralelo (~4,3 GiB de RAM). Gestiona claves virtuales por desarrollador, límites de velocidad (ej. 60 RPM y 2 peticiones simultáneas por clave) y métricas de uso, manteniendo desactivado el registro de mensajes (`turn_off_message_logging: true`) para proteger la privacidad del código.

### c. Capa de Inferencia en GPU (RTX 5070 Ti — 16 GB VRAM)

Los motores de inferencia comparten los `16.303 MiB` de VRAM de la tarjeta gráfica mediante un ajuste fino de presupuestos de memoria:

* **`sglang-chat` (`sglang-gemma4-12b` — perfil diario, puerto `30000`):** Ejecuta Gemma 4 12B QAT W4A16 íntegramente en GPU (100 % VRAM, sin paginación de expertos) para chat, código y visión. Ocupa ~12,3 GiB de VRAM (`8,78 GB` de pesos + `1,75 GB` de caché KV en FP8) y fija `99,5 GiB` de RAM mediante `mlock` para la caché jerárquica HiCache (acelerando enormemente los prefijos repetidos o *system prompts* compartidos gracias a RadixAttention). Permite atender hasta 16 peticiones simultáneas en una sola oleada.
* **`sglang-chat-26b` (`sglang-gemma4-26b` — perfil bajo demanda `--profile 26b`, puerto `30000`):** Es un contenedor alternativo que se levanta solo para tareas puntuales de máxima calidad (1–2 usuarios) con Gemma 4 26B A4B GPTQ INT4. Utiliza *Paged Experts* (mantiene 16 de los 128 expertos residentes en VRAM y los 128 en los `111 GiB` de RAM). Comparte el alias de red `sglang-chat` y el nombre de modelo servido (`gemma-4-chat`), por lo que se puede alternar entre el modelo 12B y el 26B sin reiniciar ni reconfigurar LiteLLM, Open WebUI ni VS Code.
* **`llama-autocomplete` (`llama-coder`, puerto `8080`):** Motor `llama.cpp` CUDA sirviendo Qwen2.5-Coder 1.5B (GGUF Q4_K_M). Carga todas sus capas en GPU (~2,1 GiB VRAM y ~645 MiB RAM) y divide un contexto de `32.768` tokens en 16 *slots* paralelos de `2.048` tokens con *continuous batching* y FlashAttention, logrando latencias de primer token de 95 a 282 ms.
* **`llama-embed` (puerto `8081`):** Segunda instancia de `llama.cpp` CUDA dedicada en exclusiva a embeddings RAG con BAAI/bge-m3 (GGUF Q4_K_M, 1024 dimensiones, multilingüe ES/EN). Ocupa solo ~500 MiB de VRAM y ~400 MiB de RAM con 2 *slots* paralelos. Descargar esta tarea a la GPU multiplica la velocidad de indexación por ~120–133× respecto a ejecutarla en CPU (un manual de 6.790 páginas se indexa en ~13 minutos en lugar de más de 15 horas).

*(Con el perfil diario de 12B, los tres motores activos en GPU suman ~15,2 GiB usados, dejando `665 MiB` de margen libre en la RTX 5070 Ti).*

### d. Capa de Datos y Búsqueda (CPU)

Servicios auxiliares ligeros que dan persistencia y contexto externo al stack sin tocar la VRAM:

* **`postgres-db` (`ai-postgres`, puerto `5432`):** PostgreSQL 16 Alpine (~97–128 MiB RAM). Aloja dos bases de datos independientes creadas al arranque: `litellm` (claves virtuales, usuarios y métricas del proxy) y `openwebui` (usuarios, configuraciones e historiales de chat).
* **`qdrant` (`openwebui-qdrant`, puerto `6333`):** Base de datos vectorial (~60–360 MiB RAM según volumen) que almacena los vectores generados por `llama-embed` para realizar búsquedas híbridas RAG en milisegundos.
* **`searxng` (puerto `127.0.0.1:8080`):** Metabuscador web privado basado en Granian (~97 MiB RAM). Está configurado con el formato `json` habilitado (obligatorio para que Open WebUI lea los resultados) y el *rate limiter* interno desactivado. Solo se expone en `127.0.0.1` en el host para diagnóstico local, quedando aislado de la LAN.

### e. Almacenamiento y Volúmenes Persistentes

Garantizan que los modelos, cachés compiladas y datos sobrevivan a reinicios o actualizaciones de contenedores:

* **`/srv/ai-models` (Montaje del host en solo lectura `:ro`):** Contiene los pesos de los cuatro modelos locales (`Gemma-4-12B-it-qat-w4a16-ct`, `Gemma-4-26B-A4B-GPTQ-INT4-G64`, `qwen2.5-coder-1.5b-instruct-q4_k_m.gguf` y `bge-m3-q4_k_m.gguf`).
* **`sglang-cache`:** Almacena los kernels CUDA JIT compilados específicamente para la arquitectura Blackwell (`sm120f`). Evita esperar ~14 minutos de recompilación en cada reinicio del contenedor de SGLang.
* **`postgres-data`, `qdrant-data` y `open-webui-data`:** Persisten las bases de datos relacionales, las colecciones vectoriales de RAG y los archivos subidos/configuraciones de Open WebUI (objetivo principal de las copias de seguridad periódicas).
* **`searxng-cache`:** Caché interna persistente del metabuscador.

> [!NOTE]
> **Nota sobre el flujo real de conexiones en el diagrama:** En la representación visual de arriba conviene tener en cuenta tres matices técnicos exactos de la configuración (`docker-compose.yml` y `litellm_config.yaml`):
> * **`open-webui` hacia `llama-embed`:** Open WebUI se conecta directamente a `http://llama-embed:8081/v1` para generar los embeddings RAG (no pasa a través de `litellm`), y usa `litellm` únicamente para el chat (`http://litellm:4000/v1`).
> * **`litellm` hacia `sglang-chat` y `llama-autocomplete`:** LiteLLM enruta por red interna Docker hacia `http://sglang-chat:30000/v1` y `http://llama-autocomplete:8080/v1` mediante API REST compatible con OpenAI (no gRPC).
> * **Aislamiento de `sglang-chat`:** Open WebUI no se comunica de forma directa con `sglang-chat`, sino siempre a través de `litellm`.

---

## 1. Arquitectura y reparto de recursos

| Servicio | Motor / Tecnología | Función | Consumo Hardware en Producción |
| :--- | :--- | :--- | :--- |
| **`sglang-chat`** *(perfil diario)* | SGLang `dev` (`Gemma 4 12B QAT W4A16`, **100 % VRAM**) | Chat, código y visión de alta concurrencia (`gemma-4-chat`). | **`12.020 MiB + 276 MiB` VRAM** (`8,78 GB` pesos + `1,75 GB` KV FP8: `32,7k` Full / `9,8k` SWA) + **`99,5 GiB` RAM** (HiCache `mlock`). |
| **`sglang-chat-26b`** *(perfil `--profile 26b`)* | SGLang `dev` (GPTQ INT4 G64 + Marlin + Paged Experts) | Uso puntual de máxima calidad (`Gemma 4 26B A4B`, mismo alias `gemma-4-chat`). | **~12,7 GiB VRAM** (`16/128` expertos residentes) + **~111,0 GiB RAM** (128 expertos + HiCache). |
| **`llama-autocomplete`** | `llama.cpp` server (GGUF Q4_K_M) | Autocompletado FIM en VS Code (`Qwen2.5-Coder 1.5B`). | **~2,1 GiB VRAM** (`2.166 MiB`, 16 *slots* paralelos de 2048 tokens) + **~644 MiB RAM**. |
| **`llama-embed`** | `llama.cpp` server (`GGUF Q4_K_M`, `--embeddings --pooling cls`) | Embeddings RAG multilingües (`BAAI/bge-m3`, 1024 dims, API `/v1/embeddings`). | **`~510 MiB VRAM`** (`2` *slots* paralelos de `2.048` tokens) + **`~412 MiB RAM`** (reposo). |
| **`litellm`** | LiteLLM Proxy | API Gateway único, claves por usuario, límites y métricas. | **CPU + ~4,36 GiB RAM** (4 *workers*). |
| **`open-webui`** | Open WebUI | Interfaz web de chat y cliente RAG (delega embeddings en `llama-embed`). | **CPU Xeon (`OMP_NUM_THREADS=6`) + `~669 MiB RAM`** (0 GB VRAM). |
| **`postgres-db`** | PostgreSQL 16 | Datos relacionales de LiteLLM y Open WebUI (sin bloqueos). | **CPU + ~97 MiB RAM**. |
| **`qdrant`** | Qdrant Vector DB | Base de datos vectorial para documentos RAG. | **CPU + ~60 MiB RAM** (según volumen de docs). |
| **`searxng`** | SearXNG (`docker.io/searxng/searxng:latest`, Granian) | Metabuscador web privado en formato JSON para Open WebUI. | **CPU + ~97 MiB RAM** (0 GB VRAM). |

---

## 2. Preparación de carpetas y modelos en `/srv/ai-models`

Crea un directorio para el despliegue (por ejemplo, `~/SGlang-llama`) y verifica que los tres modelos locales estén descargados en `/srv/ai-models` con estos nombres exactos:

1. `/srv/ai-models/Gemma-4-12B-it-qat-w4a16-ct` *(modelo diario oficial QAT W4A16, `9,6 GB`, 100 % VRAM para SGLang)*
2. `/srv/ai-models/Gemma-4-26B-A4B-GPTQ-INT4-G64` *(modelo bajo demanda `--profile 26b`, GPTQ INT4 `group_size=64` para SGLang)*
3. `/srv/ai-models/qwen2.5-coder-1.5b-instruct-q4_k_m.gguf` *(archivo GGUF para `llama.cpp`)*
4. `/srv/ai-models/bge-m3-q4_k_m.gguf` *(archivo GGUF `Q4_K_M` de `gpustack/bge-m3-GGUF` para embeddings RAG en GPU mediante `llama.cpp`)*

### Descarga de modelos desde Hugging Face

Si aún no tienes los modelos en `/srv/ai-models`, crea un entorno virtual ligero con `huggingface_hub` y descárgalos con el CLI `hf` (activando `HF_XET_HIGH_PERFORMANCE=1` para acelerar la transferencia):

```bash
# 1. Crear entorno virtual e instalar huggingface_hub
python3 -m venv ~/.venv-hf
~/.venv-hf/bin/pip install --upgrade huggingface_hub

# 2. Descargar Gemma 4 12B QAT W4A16 (perfil diario 100% VRAM) y aplicar ajuste de audio_config
HF_XET_HIGH_PERFORMANCE=1 ~/.venv-hf/bin/hf download \
  google/gemma-4-12B-it-qat-w4a16-ct \
  --local-dir /srv/ai-models/Gemma-4-12B-it-qat-w4a16-ct
python3 -c "
import json, shutil
p = '/srv/ai-models/Gemma-4-12B-it-qat-w4a16-ct/config.json'
shutil.copy2(p, p + '.orig')
c = json.load(open(p))
c['audio_config']['output_proj_dims'] = 640
json.dump(c, open(p, 'w'), indent=2)
"

# 3. Descargar Gemma 4 26B A4B GPTQ INT4 G64 (perfil bajo demanda --profile 26b)
HF_XET_HIGH_PERFORMANCE=1 ~/.venv-hf/bin/hf download \
  InfiniCloud/gemma-4-26B-A4B-it-GPTQ-INT4-G64 \
  --local-dir /srv/ai-models/Gemma-4-26B-A4B-GPTQ-INT4-G64

# 4. Descargar BAAI/bge-m3 Q4_K_M GGUF (Embeddings RAG en GPU con llama.cpp)
HF_XET_HIGH_PERFORMANCE=1 ~/.venv-hf/bin/hf download \
  gpustack/bge-m3-GGUF \
  bge-m3-Q4_K_M.gguf \
  --local-dir /srv/ai-models/gguf
ln -sf gguf/bge-m3-Q4_K_M.gguf /srv/ai-models/bge-m3-q4_k_m.gguf

# 5. Descargar Qwen2.5-Coder 1.5B Instruct Q4_K_M GGUF (llama.cpp)
HF_XET_HIGH_PERFORMANCE=1 ~/.venv-hf/bin/hf download \
  Qwen/Qwen2.5-Coder-1.5B-Instruct-GGUF \
  qwen2.5-coder-1.5b-instruct-q4_k_m.gguf \
  --local-dir /srv/ai-models
```

*(Nota: Si ya tienes `Qwen2.5-Coder-1.5B-Instruct-Q4_K_M.gguf` en `/srv/ai-models/gguf/`, basta con crear un enlace simbólico relativo para que sea accesible dentro del contenedor en `/models`, igual que se hace con `bge-m3-q4_k_m.gguf`:)*

```bash
ln -sf gguf/Qwen2.5-Coder-1.5B-Instruct-Q4_K_M.gguf /srv/ai-models/qwen2.5-coder-1.5b-instruct-q4_k_m.gguf
```

---

## 3. Archivos de configuración en `~/SGlang-llama`

### A. Variables de entorno (`~/SGlang-llama/.env`)

Centraliza contraseñas, claves internas y el token de Hugging Face fuera del YAML (protege el fichero con `chmod 600 .env`):

```dotenv
POSTGRES_PASSWORD=<TU_CONTRASENA_DB>
UI_PASSWORD=<TU_CONTRASENA_ADMIN_UI>
LITELLM_MASTER_KEY=sk-<TU_MASTER_KEY>
INTERNAL_API_KEY=sk-<TU_CLAVE_INTERNA>
HF_TOKEN=<TU_HF_TOKEN>
SEARXNG_SECRET=<CLAVE_SECRETA_SEARXNG_HEX>
```

*(Puedes generar `SEARXNG_SECRET` con `openssl rand -hex 32`.)*

### B. Script de inicialización de bases de datos (`~/SGlang-llama/init-db.sh`)

Crea automáticamente la base de datos adicional `openwebui` (junto a `litellm`) al arrancar PostgreSQL por primera vez:

```bash
#!/bin/bash
set -e

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<-EOSQL
    CREATE DATABASE openwebui;
EOSQL
```

### C. Configuración de LiteLLM (`~/SGlang-llama/litellm_config.yaml`)

Unifica ambos motores en un único endpoint OpenAI-compatible, lee la clave interna desde la variable de entorno `INTERNAL_API_KEY` y desactiva el guardado de mensajes completos en base de datos para proteger la privacidad del código y mantener máxima velocidad:

```yaml
model_list:
  - model_name: gemma-4-chat
    litellm_params:
      model: openai/gemma-4-chat
      api_base: http://sglang-chat:30000/v1
      api_key: os.environ/INTERNAL_API_KEY

  - model_name: qwen-coder-autocomplete
    litellm_params:
      model: openai/qwen2.5-coder-1.5b
      api_base: http://llama-autocomplete:8080/v1
      api_key: os.environ/INTERNAL_API_KEY

litellm_settings:
  drop_params: true
  modify_params: true
  request_timeout: 300
  turn_off_message_logging: true
```

### D. Configuración de SearXNG (`~/SGlang-llama/searxng/settings.yml`)

Hereda todos los motores y ajustes por defecto de SearXNG, desactiva el *rate limiter* interno para uso privado, habilita el proxy de imágenes y activa el formato **`json`** (deshabilitado por defecto en SearXNG y **obligatorio** para que Open WebUI pueda consumir los resultados). La variable de entorno `SEARXNG_SECRET` sobrescribe `server.secret_key`:

```yaml
# Configuración mínima de SearXNG para integración con Open WebUI
# Hereda todos los motores y ajustes por defecto de SearXNG
use_default_settings: true

server:
  # La clave secreta se inyecta mediante la variable de entorno SEARXNG_SECRET
  limiter: false
  image_proxy: true

search:
  formats:
    - html
    - json
```

### E. Archivo maestro (`~/SGlang-llama/docker-compose.yml`)

```yaml
services:
  sglang-chat:
    image: lmsysorg/sglang:dev
    container_name: sglang-gemma4-12b
    init: true
    restart: unless-stopped
    ipc: host
    cap_add:
      - SYS_NICE
    ulimits:
      memlock: -1
      stack: 67108864
    volumes:
      - /srv/ai-models:/models:ro
      - sglang-cache:/root/.cache/sglang
    deploy:
      resources:
        reservations:
          devices:
            - driver: nvidia
              count: 1
              capabilities: [gpu]
    environment:
      - HF_TOKEN=${HF_TOKEN}
    command: >
      python3 -m sglang.launch_server
      --model-path /models/Gemma-4-12B-it-qat-w4a16-ct
      --served-model-name gemma-4-chat
      --host 0.0.0.0
      --port 30000
      --api-key ${INTERNAL_API_KEY}
      --quantization compressed-tensors
      --enable-hierarchical-cache
      --hicache-size 100
      --schedule-policy lpm
      --context-length 32768
      --kv-cache-dtype fp8_e4m3
      --swa-full-tokens-ratio 0.30
      --mem-fraction-static 0.85
      --max-running-requests 16
      --reasoning-parser gemma4
      --tool-call-parser gemma4

  sglang-chat-26b:
    profiles: ["26b"]
    image: lmsysorg/sglang:dev
    container_name: sglang-gemma4-26b
    init: true
    restart: unless-stopped
    ipc: host
    cap_add:
      - SYS_NICE
    ulimits:
      memlock: -1
      stack: 67108864
    networks:
      default:
        aliases:
          - sglang-chat
    volumes:
      - /srv/ai-models:/models:ro
      - sglang-cache:/root/.cache/sglang
    deploy:
      resources:
        reservations:
          devices:
            - driver: nvidia
              count: 1
              capabilities: [gpu]
    environment:
      - HF_TOKEN=${HF_TOKEN}
    command: >
      python3 -m sglang.launch_server
      --model-path /models/Gemma-4-26B-A4B-GPTQ-INT4-G64
      --served-model-name gemma-4-chat
      --host 0.0.0.0
      --port 30000
      --api-key ${INTERNAL_API_KEY}
      --quantization compressed-tensors
      --moe-runner-backend marlin
      --enable-paged-experts
      --paged-experts-num-resident 16
      --enable-hierarchical-cache
      --hicache-size 100
      --schedule-policy lpm
      --context-length 32768
      --kv-cache-dtype fp8_e4m3
      --mem-fraction-static 0.82
      --max-running-requests 8
      --reasoning-parser gemma4
      --tool-call-parser gemma4

  llama-autocomplete:
    image: ghcr.io/ggml-org/llama.cpp:server-cuda
    container_name: llama-coder
    restart: unless-stopped
    volumes:
      - /srv/ai-models:/models:ro
    deploy:
      resources:
        reservations:
          devices:
            - driver: nvidia
              count: 1
              capabilities: [gpu]
    command: >
      --model /models/qwen2.5-coder-1.5b-instruct-q4_k_m.gguf
      --alias qwen2.5-coder-1.5b
      --host 0.0.0.0
      --port 8080
      --api-key ${INTERNAL_API_KEY}
      --n-gpu-layers 99
      --ctx-size 32768
      --parallel 16
      --cont-batching
      --flash-attn on

  llama-embed:
    image: ghcr.io/ggml-org/llama.cpp:server-cuda
    container_name: llama-embed
    restart: unless-stopped
    volumes:
      - /srv/ai-models:/models:ro
    deploy:
      resources:
        reservations:
          devices:
            - driver: nvidia
              count: 1
              capabilities: [gpu]
    command: >
      --model /models/bge-m3-q4_k_m.gguf
      --alias bge-m3
      --host 0.0.0.0
      --port 8081
      --api-key ${INTERNAL_API_KEY}
      --embeddings
      --pooling cls
      --n-gpu-layers 99
      --ctx-size 4096
      --batch-size 2048
      --ubatch-size 2048
      --parallel 2
      --cont-batching
      --flash-attn on
    healthcheck:
      test: ["CMD", "curl", "-f", "http://localhost:8081/health"]
      interval: 30s
      timeout: 5s
      retries: 3
      start_period: 15s

  postgres-db:
    image: postgres:16-alpine
    container_name: ai-postgres
    restart: unless-stopped
    environment:
      - POSTGRES_USER=aiadmin
      - POSTGRES_PASSWORD=${POSTGRES_PASSWORD}
      - POSTGRES_DB=litellm
    volumes:
      - postgres-data:/var/lib/postgresql/data
      - ./init-db.sh:/docker-entrypoint-initdb.d/init-db.sh:ro

  qdrant:
    image: qdrant/qdrant:latest
    container_name: openwebui-qdrant
    restart: unless-stopped
    volumes:
      - qdrant-data:/qdrant/storage

  searxng:
    image: docker.io/searxng/searxng:latest
    container_name: searxng
    restart: unless-stopped
    ports:
      - "127.0.0.1:8080:8080"
    environment:
      - SEARXNG_SECRET=${SEARXNG_SECRET}
    volumes:
      - ./searxng/settings.yml:/etc/searxng/settings.yml:ro
      - searxng-cache:/var/cache/searxng
    cap_drop:
      - ALL
    cap_add:
      - CHOWN
      - SETGID
      - SETUID

  litellm:
    image: ghcr.io/berriai/litellm:main-latest
    container_name: litellm-proxy
    restart: unless-stopped
    ports:
      - "4000:4000"
    environment:
      - DATABASE_URL=postgresql://aiadmin:${POSTGRES_PASSWORD}@postgres-db:5432/litellm
      - LITELLM_MASTER_KEY=${LITELLM_MASTER_KEY}
      - UI_USERNAME=admin
      - UI_PASSWORD=${UI_PASSWORD}
      - INTERNAL_API_KEY=${INTERNAL_API_KEY}
      - STORE_MODEL_IN_DB=True
    volumes:
      - ./litellm_config.yaml:/app/config.yaml:ro
    command: --config /app/config.yaml --port 4000 --num_workers 4
    depends_on:
      - postgres-db
      - sglang-chat
      - llama-autocomplete

  open-webui:
    image: ghcr.io/open-webui/open-webui:main
    container_name: open-webui
    restart: unless-stopped
    ports:
      - "3000:8080"
    environment:
      - OPENAI_API_BASE_URL=http://litellm:4000/v1
      - OPENAI_API_KEY=${LITELLM_MASTER_KEY}
      - ENABLE_OLLAMA_API=False
      - DATABASE_URL=postgresql://aiadmin:${POSTGRES_PASSWORD}@postgres-db:5432/openwebui
      - VECTOR_DB=qdrant
      - QDRANT_URI=http://qdrant:6333
      - DEVICE_TYPE=cpu
      - RAG_EMBEDDING_ENGINE=openai
      - RAG_EMBEDDING_MODEL=bge-m3
      - RAG_OPENAI_API_BASE_URL=http://llama-embed:8081/v1
      - RAG_OPENAI_API_KEY=${INTERNAL_API_KEY}
      - RAG_EMBEDDING_BATCH_SIZE=8
      - RAG_EMBEDDING_CONCURRENT_REQUESTS=2
      - OMP_NUM_THREADS=6
      - MKL_NUM_THREADS=6
      - OPENBLAS_NUM_THREADS=6
      - GOMP_SPINCOUNT=0
      - HF_HUB_OFFLINE=1
      - HF_TOKEN=${HF_TOKEN}
      - ENABLE_WEB_SEARCH=True
      - WEB_SEARCH_ENGINE=searxng
      - SEARXNG_QUERY_URL=http://searxng:8080/search?q=<query>
      - WEB_SEARCH_RESULT_COUNT=5
      - WEB_SEARCH_CONCURRENT_REQUESTS=10
    volumes:
      - open-webui-data:/app/backend/data
      - /srv/ai-models:/models:ro
    depends_on:
      - litellm
      - llama-embed
      - postgres-db
      - qdrant
      - searxng

volumes:
  open-webui-data:
  postgres-data:
  qdrant-data:
  sglang-cache:
  searxng-cache:
```

### F. Documentación del `docker-compose.yml`

#### 1. Servicios `sglang-chat` (perfil diario 12B) y `sglang-chat-26b` (`--profile 26b`)
* **Alternancia transparente sin tocar clientes:** ambos contenedores comparten `--served-model-name gemma-4-chat`, el puerto interno `30000` y el alias de red Docker `sglang-chat` (y se ha quitado `sglang-chat` de `litellm.depends_on`), de modo que **LiteLLM, Open WebUI y Continue no requieren ningún cambio** al alternar entre modelos.
* **Red y recursos comunes:**
  * `init: true`: evita procesos *zombie* de PyTorch/SGLang al detener o alternar entre contenedores.
  * `ipc: host`, `cap_add: [SYS_NICE]`, `ulimits: memlock: -1` y `stack: 67108864`: imprescindibles para CUDA/NCCL, política NUMA en el host Xeon y la fijación en RAM (`mlock`) de los `100 GB` de HiCache.
  * `volumes`: `/srv/ai-models:/models:ro` y `sglang-cache:/root/.cache/sglang` (conserva kernels JIT compilados para `sm120f`).
* **Perfil diario `sglang-chat` (`sglang-gemma4-12b` — `Gemma 4 12B QAT W4A16`, 100 % VRAM):**
  * Sin `--enable-paged-experts`: los `8,78 GB` de pesos residen **íntegramente en la GPU** para máxima concurrencia y contextos largos.
  * `--kv-cache-dtype fp8_e4m3`, `--swa-full-tokens-ratio 0.30` y `--mem-fraction-static 0.85`: en Gemma 4 12B las capas Full solo cuestan `~9 KB/token` frente a `~157 KB/token` en las capas SWA. Ajustar el ratio a `0.30` y subir la fracción a `0.85` permite alojar **`32.678` tokens Full y `9.803` tokens SWA** (`1,75 GB` KV FP8) en VRAM + **`1,74M` Full / `523k` SWA** en `100 GB` HiCache en RAM, dejando **`665 MiB` libres** en GPU.
  * `--max-running-requests 16`: atiende las **16 peticiones simultáneas en una sola oleada** sin colas.
* **Perfil bajo demanda `sglang-chat-26b` (`sglang-gemma4-26b` — `Gemma 4 26B A4B GPTQ INT4`, `--profile 26b`):**
  * `--moe-runner-backend marlin`, `--enable-paged-experts` y `--paged-experts-num-resident 16`: mantiene los **128 expertos MoE** en RAM (`11,5 GiB`) y fija **16 residentes por capa en VRAM**.
  * `--max-running-requests 8` y `--mem-fraction-static 0.82`: pensado para tareas puntuales de 1–2 usuarios con máxima calidad.
* **Parsers comunes:** `--reasoning-parser gemma4`, `--tool-call-parser gemma4` y `--schedule-policy lpm`.

#### 2. Servicio `llama-autocomplete` (`ghcr.io/ggml-org/llama.cpp:server-cuda`)
* `--n-gpu-layers 99`: carga todas las capas del modelo `Qwen2.5-Coder 1.5B` en la RTX 5070 Ti (`~2,1 GiB` VRAM).
* `--ctx-size 32768` y `--parallel 16`: reparte el contexto en **16 slots simultáneos** de `2.048` tokens cada uno para peticiones FIM desde VS Code.
* `--cont-batching` y `--flash-attn on`: habilita *continuous batching* y FlashAttention en GPU para mantener baja latencia (<150 ms) bajo concurrencia.

#### 3. Servicio `llama-embed` (`ghcr.io/ggml-org/llama.cpp:server-cuda`)
* Reutiliza la imagen CUDA de `llama.cpp` para servir embeddings RAG en GPU mediante la API OpenAI-compatible (`/v1/embeddings`) en el puerto interno `8081`.
* `--model /models/bge-m3-q4_k_m.gguf` y `--alias bge-m3`: modelo `BAAI/bge-m3` cuantizado en `Q4_K_M` (`418 MB` en disco, **1024 dimensiones**, multilingüe ES/EN, compatible con las colecciones existentes de Qdrant).
* `--embeddings` y `--pooling cls`: habilita el modo *embeddings* con *CLS pooling* nativo de `bge-m3`.
* `--n-gpu-layers 99`, `--ctx-size 4096`, `--batch-size 2048`, `--ubatch-size 2048`, `--parallel 2`, `--cont-batching` y `--flash-attn on`: descarga todas las capas a la GPU (`~506 MiB` VRAM en total), ofrece **2 *slots* concurrentes de `2.048` tokens** y mantiene `--batch-size` igual a `--ubatch-size` para evitar avisos de recorte en el servidor de embeddings.
* `healthcheck`: sondea `http://localhost:8081/health` cada `30s` (sobrescribe el *healthcheck* por defecto de la imagen, que apunta al puerto `8080` de `llama-autocomplete`).

#### 4. Servicios `postgres-db`, `qdrant` y `searxng`
* `postgres-db` (`postgres:16-alpine`): almacena usuarios, claves virtuales y métricas de LiteLLM (base `litellm`) y usuarios/historiales de Open WebUI (base `openwebui`, creada automáticamente al inicio mediante `./init-db.sh`).
* `qdrant` (`qdrant/qdrant:latest`): base de datos vectorial persistida en `qdrant-data` para indexar documentos de RAG sin consumir VRAM.
* `searxng` (`docker.io/searxng/searxng:latest`): metabuscador web privado (servidor Granian) accesible internamente por Open WebUI en `http://searxng:8080`.
  * El puerto se publica solo en `127.0.0.1:8080:8080` para pruebas y diagnóstico local desde el propio servidor sin exponerlo a la LAN.
  * Monta `./searxng/settings.yml` en modo solo lectura (`:ro`) con formato `json` habilitado y `limiter: false`, recibe `SEARXNG_SECRET` desde `.env` y ejecuta el contenedor con `cap_drop: [ALL]` añadiendo únicamente `CHOWN`, `SETGID` y `SETUID`.

#### 5. Servicio `litellm` (`ghcr.io/berriai/litellm:main-latest`)
* Expone el puerto `4000` como puerta de enlace única (`/v1/chat/completions` y UI en `/ui`).
* `--num_workers 4`: levanta 4 *workers* HTTP en paralelo.
* `INTERNAL_API_KEY`: inyectada al entorno para que `litellm_config.yaml` la resuelva mediante `os.environ/INTERNAL_API_KEY`.
* `STORE_MODEL_IN_DB=True`: permite gestionar modelos y claves virtuales desde la UI; si se cambia la ruta de un modelo en `litellm_config.yaml`, conviene reiniciar el servicio (y actualizar/limpiar en la UI si persistió un alias anterior).

#### 6. Servicio `open-webui` (`ghcr.io/open-webui/open-webui:main`)
* Expone la interfaz web en el puerto `3000` (mapeado al `8080` interno) apuntando a `http://litellm:4000/v1` con `ENABLE_OLLAMA_API=False`.
* **Embeddings RAG en GPU vía `llama-embed`:** `RAG_EMBEDDING_ENGINE=openai`, `RAG_EMBEDDING_MODEL=bge-m3`, `RAG_OPENAI_API_BASE_URL=http://llama-embed:8081/v1`, `RAG_OPENAI_API_KEY=${INTERNAL_API_KEY}`, `RAG_EMBEDDING_BATCH_SIZE=8` y `RAG_EMBEDDING_CONCURRENT_REQUESTS=2` (emparejado con `--parallel 2` en `llama-embed` para evitar saturarlo con peticiones ilimitadas).
  * *Nota sobre `PersistentConfig`:* en una base de datos PostgreSQL existente donde ya existan filas `rag.embedding_*` o `rag.openai.*` en la tabla `config`, Open WebUI prioriza la BD sobre las variables de entorno; hay que ajustarlas desde **Admin Panel > Settings > Documents** o borrar esas 6 filas (`rag.embedding_engine`, `rag.embedding_model`, `rag.embedding_batch_size`, `rag.embedding_concurrent_requests`, `rag.openai.api_base_url`, `rag.openai.api_key`) antes de recrear `open-webui`.
* **Control de hilos CPU (NUMA):** `OMP_NUM_THREADS=6`, `MKL_NUM_THREADS=6`, `OPENBLAS_NUM_THREADS=6` y `GOMP_SPINCOUNT=0` limitan cualquier librería numérica/OpenMP dentro del contenedor a **1 socket NUMA (6 núcleos)** para evitar la contención entre sockets (`~40 %` de tiempo en kernel) observada en este servidor dual Xeon Bronze 3204.
* `HF_HUB_OFFLINE=1`: garantiza operación 100 % *offline* para los modelos locales sin intentar descargas desde Hugging Face.
* Variables de búsqueda web con SearXNG: `ENABLE_WEB_SEARCH=True`, `WEB_SEARCH_ENGINE=searxng`, `SEARXNG_QUERY_URL=http://searxng:8080/search?q=<query>`, `WEB_SEARCH_RESULT_COUNT=5` y `WEB_SEARCH_CONCURRENT_REQUESTS=10`.
  * *Nota sobre `PersistentConfig`:* en una base de datos PostgreSQL existente donde ya existan las filas `web.search.*` en la tabla `config`, Open WebUI prioriza la BD sobre las variables de entorno; hay que ajustarlas desde **Admin Panel > Settings > Web Search** o borrar esas 5 filas antes de recrear `open-webui` para que vuelva a leerlas desde el entorno.

#### 7. Volúmenes persistentes
* `open-webui-data`: configuraciones, sesiones y archivos subidos en Open WebUI.
* `postgres-data`: bases de datos relacionales `litellm` y `openwebui`.
* `qdrant-data`: colecciones vectoriales de RAG.
* `sglang-cache`: kernels CUDA JIT compilados (`sm120f`) en `/root/.cache/sglang` para evitar recompilar ~14 minutos en reinicios o recreaciones del contenedor.
* `searxng-cache`: caché persistente interna de SearXNG en `/var/cache/searxng`.

---

## 4. Pasos de despliegue y configuración inicial

1. **Dar permisos y abrir firewall en el servidor Xeon:**
   ```bash
   cd ~/SGlang-llama
   chmod 600 .env
   chmod +x init-db.sh
   sudo ufw allow 3000/tcp
   sudo ufw allow 4000/tcp
   ```

2. **Levantar los contenedores y revisar logs de GPU:**
   ```bash
   docker compose up -d
   docker compose logs -f sglang-chat
   ```
   *(Espera hasta ver `The server is fired up and ready to roll!`. En el primer arranque compilará los kernels JIT para Blackwell `sm120f` durante ~15 minutos; en los siguientes arranques con el volumen `sglang-cache` tardará ~2-3 minutos).*

   *Tip para alternar entre Gemma 4 12B (diario) y Gemma 4 26B A4B (uso puntual) sin reiniciar LiteLLM, Open WebUI ni llama.cpp:*
   ```bash
   # Pasar al modelo 26B A4B (bajo demanda)
   cd ~/SGlang-llama
   docker stop sglang-gemma4-12b && docker rm sglang-gemma4-12b
   docker compose --profile 26b up -d --no-deps sglang-chat-26b

   # Volver al modelo 12B (diario, 100% VRAM)
   cd ~/SGlang-llama
   docker stop sglang-gemma4-26b && docker rm sglang-gemma4-26b
   docker compose up -d --no-deps sglang-chat
   ```

   *Tip para cambios solo en búsqueda web / interfaz (sin reiniciar los motores de GPU):*
   ```bash
   docker compose up -d --no-deps searxng open-webui
   curl -sS "http://127.0.0.1:8080/search?q=docker&format=json" | head -c 400
   ```

3. **Crear las claves de los desarrolladores en LiteLLM:**
   * Abre `http://172.16.0.20:4000/ui` e inicia sesión con `admin` y el valor de `UI_PASSWORD` en `.env`.
   * Ve a **Virtual Keys > Create New Key**, genera una clave por usuario (`dev-1`, `dev-2`...), asígnales ambos modelos y pon un límite recomendado de **60 RPM** y **2 peticiones simultáneas** (`max_parallel_requests: 2`).

4. **Configurar Open WebUI (Visión, RAG optimizado en CPU, Búsqueda Web, Built-in Tools y Métricas):**
   * Abre `http://172.16.0.20:3000` (el primer usuario que se registre será el administrador).
   * **Visión (`Workspace > Models > gemma-4-chat`):** marca la casilla **Vision** y guarda.
   * **RAG / Documentos (`Admin Panel > Settings > Documents`):**
     * Activa **Hybrid Search**.
     * Configura **`Chunk Size: 2000`**, **`Chunk Overlap: 200`**, **`Embedding Batch Size: 8`** y **`Embedding Concurrent Requests: 2`** (alineado con `--parallel 2` en `llama-embed` para evitar colas o saturación).
     * **Desactiva `PDF Extract Images (OCR)`** para PDFs con texto seleccionable nativo (evita ejecutar RapidOCR sobre cada diagrama/imagen en CPU).
   * **Búsqueda web con SearXNG y optimización de contexto (`Workspace > Models > gemma-4-chat`):**
     * Verifica que en **Admin Panel > Settings > Web Search** esté activo `searxng` con la URL interna `http://searxng:8080/search?q=<query>`.
     * En `gemma-4-chat`, configura **`Function Calling: Native`** y marca **`Default Features: Web Search`**.
     * En **`Built-in Tools`**, deja activas únicamente **`web_search`**, **`knowledge`** y **`time`**, y desactiva el resto (`calendar`, `automations`, `notes`, `tasks`, `memory`, `chats`, `code_interpreter`, `user_input`, `files`, `notifications`, `subagents`, `channels`, `image_generation`). Con todas activas, Open WebUI inyecta ~5.700 tokens de esquemas JSON en cada petición.
     * *(Tras modificar `Built-in Tools` o metadatos del modelo en BD, recarga la pestaña con `F5` para refrescar la caché `GET /api/models`.)*
   * **Métricas por petición (tokens, velocidad `tok/s`, TTFT y latencia):**
     * Habilita la capacidad **`Usage`** (`meta.capabilities.usage = true`) en `gemma-4-chat` para que Open WebUI solicite `stream_options: {"include_usage": true}` a LiteLLM/SGLang.
     * Instala y activa el filtro global **`request_metrics`** (`Admin Panel > Functions`, tipo `filter`, activo y global): mide `t_start`, primer token (`TTFT`) y fin de generación, enriquece el campo `usage` del icono de información `(i)` con `response_token/s`, `prompt_token/s`, `total_duration` y `approximate_total`, y emite la línea de estado `⚡ tok/s · TTFT · tokens (in / out) · duración` en cada respuesta.

5. **Configurar VS Code (extensión Continue) en los equipos del equipo (`~/.continue/config.yaml`):**
   ```yaml
   name: Empresa AI Stack
   version: 1.0.0
   schema: v1

   models:
     - name: Gemma 4 (Chat / Vision — 12B diario / 26B perfil 26b)
       provider: openai
       model: gemma-4-chat
       apiBase: http://172.16.0.20:4000/v1
       apiKey: sk-clave-personal-del-desarrollador
       capabilities:
         - image_input
       roles:
         - chat
         - edit
         - apply

     - name: Qwen2.5 Coder (Autocomplete)
       provider: openai
       model: qwen-coder-autocomplete
       apiBase: http://172.16.0.20:4000/v1
       apiKey: sk-clave-personal-del-desarrollador
       autocompleteOptions:
         debounceDelay: 400
         maxPromptTokens: 1500
       roles:
         - autocomplete
   ```

---

## 5. Cosas críticas a tener en cuenta en producción

* **Drivers NVIDIA y CUDA 12.8+:** Tu RTX 5070 Ti (Blackwell, `sm_120`) requiere drivers **570.xx o superiores** en el host Linux (verificado con `580.196.07`) y la imagen `lmsysorg/sglang:dev` con soporte CUDA 13.
* **Límites de memoria del host (`ulimit`):** Si SGLang reporta error al fijar memoria en RAM (`mlock`), verifica en el servidor anfitrión que `/etc/security/limits.conf` tenga `* soft memlock unlimited` y `* hard memlock unlimited`. En contenedor Docker con `ulimits.memlock: -1`, `RLIMIT_MEMLOCK` queda ilimitado (`VmLck` ~97,6 GB con HiCache activo).
* **System prompts compartidos:** Para maximizar el *cache hit* de **RadixAttention** y los 100 GB de **HiCache**, coloca siempre las reglas fijas del equipo al principio del prompt (usando `.continue/rules/` en Git y modelos preconfigurados en Open WebUI) sin variables dinámicas como la hora o el nombre de usuario.
* **Escalado a 40 usuarios:** Para autocompletado (`llama-autocomplete`), si llegáis a 40 puestos simultáneos, cambia `--parallel 16` por `--parallel 32` y sube `debounceDelay` en Continue a `500` ms. Para chat (`gemma-4-chat`), mantén `max_parallel_requests: 2` por clave o en cola de LiteLLM para evitar paginación excesiva de expertos por PCIe.
* **Subidas de PDF grandes y reinicios de Open WebUI:** los embeddings RAG (`BAAI/bge-m3` `Q4_K_M`, `1024` dims) se ejecutan ahora **en GPU mediante `llama-embed`** (`~40–44 chunks/s` medidos en lotes de `8` chunks de ~455 tokens), lo que supone **~120–133× más velocidad** que ejecutar `bge-m3` en FP32 sobre los 2 × Xeon Bronze 3204 (`~0,33 chunks/s`, unos `~3 s/chunk` en CPU):
  * **Un PDF normal de 50 páginas** (~60 fragmentos) tarda **~2 segundos**.
  * **Un manual completo como `refman-8.0-en.pdf`** (MySQL 8.0, **6.790 páginas / 16,27 MB de texto puro → `11.999` chunks**) terminó en **`12 min 51 s`** completos (`status: completed`, frente a **>6 h sin finalizar / ~15–20 horas** estimadas en CPU):
    * **Extracción de texto:** completada en **`4 min 05 s`** (`19:18:42` → `19:22:47`).
    * **1ª pasada de embeddings (`file-7a45f72e-...`):** completada en **`3 min 58 s`** (`19:22:52` → `19:26:50`, **`11.999` vectores** guardados en `open-webui_files` a **~50 chunks/s** reales).
    * **2ª pasada (colección Conocimiento `Bases de datos`):** completada en **`4 min 32 s`** (`19:27:01` → `19:31:33`, **`11.990` vectores** guardados en `open-webui_knowledge`).
  * **Solo se indexa una vez:** cuando termina y se guarda en Qdrant, las búsquedas RAG en el chat son instantáneas (milisegundos) y persisten aunque se reinicie el servidor.
  * **No reinicies `open-webui` ni `llama-embed`** mientras haya archivos en estado `pending` o `processing`, ya que Open WebUI no reanuda automáticamente trabajos interrumpidos tras un reinicio (habría que limpiar la fila `pending` en PostgreSQL y el fichero en `/app/backend/data/uploads/`).
* **Margen de VRAM en la RTX 5070 Ti:** con el perfil diario `sglang-gemma4-12b`, `llama-coder` y `llama-embed` activos simultáneamente quedan **`665 MiB` libres** (margen cómodo para cargas intensivas y Visión). Al activar puntualmente `--profile 26b` (`sglang-gemma4-26b`), quedan `~189–201 MiB` libres (si fuera necesario más margen en 26B, bajar `--mem-fraction-static` de `0.82` a `0.78` libera `~650 MiB`).
* **Copias de seguridad:** Programa un *backup* periódico de los volúmenes Docker `postgres-data`, `qdrant-data` y `open-webui-data`.

---

## 6. Reparto real verificado en GPU y CPU/RAM

Medición obtenida sobre el servidor dual Xeon Bronze 3204 (`172.16.0.20`, RTX 5070 Ti 16 GB, `470,1 GiB` RAM) con el stack completo operativo (**perfil diario:** `sglang-gemma4-12b` con `Gemma-4-12B-it-qat-w4a16-ct` **100 % VRAM** y HiCache de `100 GB` en RAM; `llama-coder` con `Qwen2.5-Coder 1.5B` Q4_K_M; `llama-embed` con `bge-m3` Q4_K_M):

### GPU (RTX 5070 Ti — `16.303 MiB` totales)

* **Usado:** `15.174 MiB` (~14,8 GiB) · **Libre:** **`665 MiB`**

| Servicio / Proceso | VRAM usada | Qué tiene en GPU |
| :--- | :---: | :--- |
| **`sglang-gemma4-12b`** (`sglang::scheduler` + `python3`) | **`12.020 MiB` + `276 MiB`** | `8,78 GB` pesos completos (`Gemma 4 12B QAT W4A16`, **0 paginación**) + `1,75 GB` KV Cache FP8 (`32.678` tokens Full / `9.803` SWA) + `0,62 GB` CUDA graphs + overhead CUDA/Triton |
| **`llama-coder`** (`/app/llama-server`) | **`2.166 MiB`** | Modelo `Qwen2.5-Coder 1.5B` completo (`--n-gpu-layers 99`) + 16 *slots* |
| **`llama-embed`** (`/app/llama-server`) | **`498 MiB`** | Modelo `BAAI/bge-m3` `Q4_K_M` completo (`--n-gpu-layers 99`, `--embeddings --pooling cls`) + 2 *slots* de `2.048` tokens |

![Salida de nvidia-smi en el servidor con el stack completo en ejecución](./img/servidor-nvidia-smi.png)

### Estado de los contenedores (`docker ps`)

![Salida de docker ps en el servidor con el stack completo en ejecución](./img/servidor-docker-ps.png)

### CPU / RAM del servidor (`470,1 GiB` totales)

| Servicio | RAM usada | % RAM | Qué tiene en RAM / CPU |
| :--- | :---: | :---: | :--- |
| **`sglang-gemma4-12b`** | **`99,49 GiB`** | `21,17 %` | **HiCache fijado con `mlock`** (`14,29 GiB` Full / `1,74M` tokens + `85,71 GiB` SWA / `523k` tokens) |
| **`litellm-proxy`** | `4,28 GiB` | `0,91 %` | Proxy API (4 workers) |
| **`open-webui`** | `1,54 GiB` | `0,33 %` | Interfaz web + cliente RAG (`OMP_NUM_THREADS=6`) |
| **`llama-coder`** | `647,4 MiB` | `0,13 %` | Servidor HTTP + buffers |
| **`llama-embed`** | `386,0 MiB` | `0,08 %` | Servidor HTTP de embeddings (`bge-m3` Q4_K_M) |
| **`openwebui-qdrant`** | `360,1 MiB` | `0,07 %` | Base de datos vectorial (`~24k` vectores totales) |
| **`ai-postgres`** | `127,6 MiB` | `0,03 %` | Base de datos relacional |
| **`searxng`** | `96,8 MiB` | `0,02 %` | Metabuscador web privado (Granian) para Open WebUI |

> **Nota:** En el perfil diario (`sglang-gemma4-12b`), **tanto los pesos como el cálculo de Gemma 4 12B residen al 100 % en la GPU**; la RAM del Xeon solo se usa para los `100 GB` de caché KV jerárquica (HiCache). En el perfil bajo demanda (`--profile 26b`), la RAM aloja además los 128 expertos MoE (`11,5 GiB`) paginados hacia la GPU por PCIe.

### Comandos rápidos de monitorización

```bash
# Estado de los contenedores en ejecución
docker ps --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}'

# Uso de VRAM por proceso en GPU
nvidia-smi --query-compute-apps=pid,process_name,used_memory --format=csv

# Uso de CPU y RAM por contenedor
docker stats --no-stream --format 'table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}\t{{.MemPerc}}'
```

---

## 7. Registro técnico: qué se hizo con el modelo y para que funcionara SGLang

Para lograr ejecutar **Gemma 4 26B A4B** junto con **Qwen2.5-Coder 1.5B** dentro de los **16 GB de VRAM** de la RTX 5070 Ti (`sm_120` Blackwell) fue necesario resolver varias incompatibilidades entre formatos de cuantización y `paged_experts` en SGLang:

### A. Evolución y selección del checkpoint de Gemma 4 26B
1. **`nvidia/Gemma-4-26B-A4B-NVFP4` (`modelopt_fp4`):** descargado en `/srv/ai-models/Gemma-4-26B-A4B-NVFP4` y probado tanto con `lmsysorg/sglang:latest` como con `lmsysorg/sglang:dev`. Falló con `--enable-paged-experts` en los tres backends posibles:
   * Backend automático (`flashinfer_cutlass`): `RuntimeError: Paged experts: requires the triton or Marlin MoE runner, the layer's method uses flashinfer_cutlass`.
   * Backend `marlin`: `AssertionError: Only gated SiLU/SiTU is supported, got gelu.` (Gemma 4 utiliza activación `gelu`, no soportada por el kernel `marlin` sobre `modelopt_fp4`).
   * Backend `triton`: `RuntimeError: The size of tensor a (128) must match the size of tensor b (16) at non-singleton dimension 0` en `modelopt_quant.py:_compute_gemm1_alphas` (bug al combinar 128 expertos totales con 16 residentes en VRAM).
2. **`cyankiwi/gemma-4-26B-A4B-it-AWQ-4bit` (`compressed-tensors`):** probado en `lmsysorg/sglang:latest` con `triton`; rechazado por `paged_experts` con `RuntimeError: Paged experts: CompressedTensorsFusedMoEMethod experts are not supported`.
3. **`InfiniCloud/gemma-4-26B-A4B-it-GPTQ-INT4-G64` (`compressed-tensors`, INT4 `group_size=64`):** modelo final adoptado en `/srv/ai-models/Gemma-4-26B-A4B-GPTQ-INT4-G64` (15 GB en disco). Con `lmsysorg/sglang:dev` y `--moe-runner-backend marlin`, SGLang selecciona `CompressedTensorsWNA16MarlinMoEMethod`, que sí es compatible con `paged_experts` y Gemma 4 (`gelu`). *(Nota: previamente falló con `--moe-runner-backend triton` porque Triton WNA16 exige `group_size` 32 o 128 sin `actorder`, mientras que Marlin sí soporta `group_size=64` con `actorder: weight`).*

### B. Ajustes críticos aplicados en SGLang y Docker
1. **Cambio de imagen a `lmsysorg/sglang:dev`:** necesaria para disponer del soporte actualizado de `CompressedTensorsWNA16MarlinMoEMethod` junto con `paged_experts` y CUDA 13 para Blackwell (`sm_120f`).
2. **Dimensionado de expertos residentes y VRAM (`--paged-experts-num-resident 16` + `--mem-fraction-static 0.82`):**
   * En las versiones actuales de SGLang, `--enable-paged-experts` exige especificar `--paged-experts-num-resident`.
   * Con `32` expertos residentes y `--mem-fraction-static 0.75`, el presupuesto restante de KV cache era insuficiente y fallaba con `ValueError: SWA pool (616 tokens) cannot hold even one request: the prefill admission floor is sliding_window_size (1023) + page_size (1)`.
   * Reducir a `16` expertos residentes y subir `--mem-fraction-static` a `0.82` dejó `5,72 GB` de pesos residentes y `4,84 GB` para el KV cache (`56.332` tokens Full / `45.065` tokens SWA), coexistiendo sin OOM con los `2.154 MiB` de `llama-coder`.
3. **Permiso NUMA (`cap_add: [SYS_NICE]`):** añadido para eliminar las restricciones de política de memoria NUMA en el host Xeon.
4. **Persistencia de caché JIT (`sglang-cache:/root/.cache/sglang`):** en el primer arranque en Blackwell (`sm_120f`), SGLang compila 21 kernels CUDA con `nvcc` durante la captura de CUDA graphs (`853,65 s` / ~14,2 minutos). Al persistir `/root/.cache/sglang` en un volumen Docker, ese tiempo bajó a **`22,73 s`** en prefill y **`1,79 s`** en decode.

### C. Ajuste aplicado al perfil diario `Gemma 4 12B QAT W4A16` (`google/gemma-4-12B-it-qat-w4a16-ct`)
1. **Corrección de `audio_config.output_proj_dims` en `config.json`:** el checkpoint oficial define `audio_embed_dim: 640` sin `output_proj_dims`, por lo que `transformers` / `gemma4_unified.py` asumía `1536` y fallaba en carga con `AssertionError: Attempted to load weight (torch.Size([3840, 640])) into parameter (torch.Size([3840, 1536]))`. Añadir `"output_proj_dims": 640` en `audio_config` (con respaldo `config.json.orig`) resuelve el problema por completo.
2. **Rebalanceo del *pool* KV híbrido (`--swa-full-tokens-ratio 0.30` + `--mem-fraction-static 0.85`):** con los valores por defecto (`0.8` y `0.78`), el 94 % del presupuesto KV iba a capas SWA (`~157 KB/tok`) dejando solo `6.670` tokens Full (`~9 KB/tok`) y `1.637 MiB` sin usar. Con `0.30` y `0.85`, el *pool* GPU sube a **`32.678` tokens Full y `9.803` SWA** (`1,75 GB` FP8, ~5× más capacidad) manteniendo **`665 MiB` libres**.
3. **Contenedores con `init: true`:** añadido en `sglang-chat` y `sglang-chat-26b` para evitar procesos *zombie* de PyTorch/SGLang al detener o alternar perfiles.

---

## 8. Benchmark de velocidad y concurrencia

Pruebas ejecutadas directamente contra el proxy LiteLLM (`http://localhost:4000/v1/chat/completions`, *streaming* SSE con `include_usage`) sobre el servidor en producción (`172.16.0.20`):

### A. Perfil diario — `Gemma 4 12B QAT W4A16` (`100 %` VRAM, sin `paged_experts`)

#### A1. Barrido de concurrencia (`max_tokens=128`, prompt de `benchmark.sh`, `346` tokens entrada)

| Concurrencia | Peticiones OK | Pared total | TTFT medio | Latencia total media | Decode / usuario | Efectiva / usuario | ITL media | Throughput agregado |
| :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **1 usuario** | `1 / 1` | `2,072 s` | `0,797 s` | `2,070 s` | **`100,58 tok/s`** | `61,84 tok/s` | `10,02 ms` | `61,79 tok/s` |
| **2 usuarios** | `2 / 2` | `1,989 s` | `0,416 s` | `1,845 s` | **`90,57 tok/s`** | `69,79 tok/s` | `11,26 ms` | `128,71 tok/s` |
| **4 usuarios** | `4 / 4` | `4,490 s` | `2,882 s` | `4,438 s` | **`83,28 tok/s`** | `28,84 tok/s` | `12,25 ms` | `114,03 tok/s` |
| **8 usuarios** | `8 / 8` | `2,031 s` | `0,228 s` | `1,954 s` | **`74,20 tok/s`** | `65,55 tok/s` | `13,59 ms` | **`504,31 tok/s`** |
| **16 usuarios** | **`16 / 16`** | **`2,300 s`** | **`0,319 s`** *(p95 `0,352 s`)* | **`2,181 s`** | **`68,81 tok/s`** *(mín `66,0`)* | **`58,73 tok/s`** | **`14,66 ms`** | **`890,43 tok/s`** |

#### A2. Pruebas largas con `benchmark.sh` (`max_tokens=2048`)

| Escenario | Peticiones OK | Pared total | Tokens totales | Decode / usuario | ITL media | Latencia total | Throughput agregado |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **1 usuario** | `1 / 1` | `25,35 s` | `2.048` | **`80,79 tok/s`** | **`12,38 ms`** | `25,35 s` | `80,79 tok/s` |
| **16 usuarios** | **`16 / 16`** | **`50,77 s`** | **`32.768`** | **`54,70 tok/s`** *(`40,8–69,8`)* | **`19,21 ms`** | `39,32 s` *(`29,3–50,2 s`)* | **`645,47 tok/s`** |

*(GPU bajo estrés de 16 usuarios × `2.048` tokens: `98–100 %`, `15.174 MiB` usados / `665 MiB` libres, `55–60 °C`, `185–197 W`, `0` errores, `0` OOM. Nota: `benchmark.sh` inicia el cronómetro tras abrir la conexión HTTP, por lo que su `TTFT` solo mide el primer evento SSE; el TTFT real end-to-end medido en A1 fue `0,319 s` para 16 usuarios).*

#### A3. Efecto de RadixAttention + HiCache en `Gemma 4 12B` (`2.451` tokens de prefijo común, `max_tokens=32`)

| Estado de caché | Tokens prompt | TTFT | Latencia total | Velocidad efectiva | Velocidad decode |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **Cold (1ª petición)** | `2.451` | `0,828 s` | `1,224 s` | `26,15 tok/s` | `80,75 tok/s` |
| **Warm (2ª petición, prefijo reutilizado)** | `2.451` | **`0,173 s`** *(-79 %, **4,8×**)* | **`0,565 s`** *(~2,2× más rápida)* | `56,60 tok/s` | `81,54 tok/s` |

### B. Perfil bajo demanda (`--profile 26b`) — `Gemma 4 26B A4B` (`paged_experts` 16/128)

#### B1. `gemma-4-chat` 26B (`max_tokens=128`)

| Concurrencia | Peticiones OK | TTFT medio | Latencia total media | Velocidad por usuario (decode) | Velocidad efectiva por usuario | Throughput agregado |
| :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **1 usuario** | `1 / 1` | `0,820 s` | `3,878 s` | **`41,53 tok/s`** | `33,00 tok/s` | `32,97 tok/s` |
| **2 usuarios** | `2 / 2` | `0,617 s` | `6,586 s` | **`21,28 tok/s`** | `19,43 tok/s` | **`38,82 tok/s`** |
| **4 usuarios** | `4 / 4` | `9,520 s` | `35,953 s` | `4,80 tok/s` | `3,56 tok/s` | `14,22 tok/s` |
| **8 usuarios** | `8 / 8` | `0,749 s` | `32,238 s` | `4,03 tok/s` | `3,97 tok/s` | `31,68 tok/s` |
| **16 usuarios** | `16 / 16` | `16,943 s` *(2ª ola: `31,1 s`)* | `44,670 s` *(máx `58,4 s`)* | **`4,62 tok/s`** | `3,16 tok/s` | `35,05 tok/s` |

* **Prueba de estrés 16 usuarios (`benchmark.sh`, `max_tokens=2048`, límite `240 s`):** **`0 / 16`** completadas en `240 s` (8 peticiones en cola caducaron a los `180,4 s` por el *timeout* de `benchmark.sh`; las 8 activas rindieron **`27,01–27,96 tok/s` agregados / `~3,4–3,5 tok/s` por usuario**, necesitando **`~9,5–10 min` por oleada**).
* **RadixAttention + HiCache 26B (`2.226` tokens prefijo, `max_tokens=32`):** Cold TTFT `1,657 s` (`2,634 s` total) → Warm TTFT **`0,466 s`** *(-72 %)* (`1,342 s` total).

### C. `qwen-coder-autocomplete` (`Qwen2.5-Coder 1.5B Q4_K_M`, 16 *slots*, `max_tokens=64`)

| Concurrencia | Peticiones OK | TTFT medio | Latencia total media | Velocidad por usuario (decode) | Velocidad efectiva por usuario | Throughput agregado |
| :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **1 usuario** | `1 / 1` | **`95 ms`** | `0,338 s` | **`259,24 tok/s`** | `189,09 tok/s` | `188,51 tok/s` |
| **4 usuarios** | `4 / 4` | `107 ms` | `0,622 s` | `122,55 tok/s` | `103,49 tok/s` | `374,70 tok/s` |
| **8 usuarios** | `8 / 8` | `144 ms` | `0,886 s` | `85,04 tok/s` | `72,42 tok/s` | **`537,65 tok/s`** |
| **16 usuarios** | `16 / 16` | `282 ms` | `1,887 s` | `39,29 tok/s` | `33,95 tok/s` | `511,76 tok/s` |

### D. `llama-embed` (`bge-m3` Q4_K_M en GPU — indexación RAG real de `refman-8.0-en.pdf`)

Medición en vivo sobre el manual completo de MySQL 8.0 (`refman-8.0-en.pdf`, **6.790 páginas → `11.999` chunks**, `batch_size=8`, `concurrent_requests=2`):

| Fase | Ventana horaria | Duración | Detalle / Throughput |
| :--- | :---: | :---: | :--- |
| **Extracción de texto** | `19:18:42` → `19:22:47` | **`4 min 05 s`** | `16,27 MB` de texto puro (`rag.pdf_extract_images = false`) |
| **1ª pasada de embeddings (`file-7a45f72e-...`)** | `19:22:52` → `19:26:50` | **`3 min 58 s`** | **`11.999` vectores** guardados en Qdrant (**~50 chunks/s** reales) |
| **2ª pasada (colección Conocimiento `Bases de datos`)** | `19:27:01` → `19:31:33` | **`4 min 32 s`** | **`11.990` vectores** guardados en `open-webui_knowledge` (`status: completed`) |
| **Total real** | `19:18:42` → `19:31:33` | **`12 min 51 s`** | Frente a **>6 h sin terminar** (`~15–20 h` est.) en CPU FP32 (`~0,33 chunks/s`) |

### E. Comparativa global con `benchmark.sh`: SGLang actual (`12B` vs `26B`) vs Ollama y SGLang anterior

Referencia cruzada con las mediciones previas documentadas en [`docs/02-fase-pruebas-motores.md`](../../docs/02-fase-pruebas-motores.md) y [`docs/04-informe-rendimiento-motores.md`](../../docs/04-informe-rendimiento-motores.md) sobre el mismo servidor (`172.16.0.20`, RTX 5070 Ti 16 GB):

| Motor y modelo | Arquitectura VRAM | 1 usr: Decode | 1 usr (`2.048` tok) | Concurrencia (`16 / 30` usr) | Throughput agregado | Estabilidad bajo carga |
| :--- | :--- | :---: | :---: | :--- | :---: | :--- |
| **Ollama anterior** (`qwen2.5:7b`) | 100 % VRAM (motor dedicado) | **`128,44 tok/s`** | `15,95 s` (`7,79 ms` ITL) | `10 / 30` usr: secuencial/desigual (`46,8–112,1 tok/s`/turno) | N/A *(secuencial)* | Baja (truncamientos `1.511–1.892` tok) |
| **SGLang anterior** (`Qwen2.5-7B-Instruct-AWQ`) | 100 % VRAM (motor dedicado) | `25,94 tok/s` | `75,07 s` (`38,58 ms` ITL) | `10 / 30` usr: `22,1–22,7 tok/s`/hilo (`~87,7 s`) | `~660 tok/s` *(30 usr)* | Alta |
| **SGLang `26B`** (`Gemma-4-26B-A4B`, perfil `26b`) | **`paged_experts` 16/128** + HiCache (comparte 16 GB) | `41,53 tok/s` *(`128` tok)* | — | `16` usr `128` tok: **`4,62 tok/s`** (`58,4 s`); `2.048` tok: **`0/16` en `240 s`** | **`27–39 tok/s`** | Sin OOM, pero **cola/timeouts** en salidas largas |
| **SGLang `12B` diario** (`Gemma-4-12B-QAT-W4A16`) | **100 % VRAM** (`32,7k` Full / `9,8k` SWA) + HiCache (comparte 16 GB) | **`100,58 tok/s`** *(`128` tok)* | **`80,79 tok/s` en `25,35 s`** (`12,38 ms` ITL) | `16` usr `128` tok: **`68,81 tok/s` (`2,30 s`)**; `2.048` tok: **`54,70 tok/s` (`50,77 s`)** | **`890,4 tok/s`** *(`128` tok)* · **`645,5 tok/s`** *(`2.048` tok)* | **Excelente (`16/16` OK, `665 MiB` VRAM libres)** |

### F. Conclusiones operativas de velocidad y contextos largos
* **Perfil diario `Gemma 4 12B` (100 % VRAM):** el salto frente a `26B` con `paged_experts` es masivo: **`25,4×` menos tiempo total** en 16 usuarios × `128` tokens (`2,30 s` vs `58,44 s`), **`53×` menor TTFT** (`0,319 s` vs `16,94 s`), **`14,9×` más velocidad por usuario** (`68,81` vs `4,62 tok/s`) y **`16/16` OK en `50,77 s`** incluso generando `2.048` tokens por alumno (`32.768` tokens totales a **`645,47 tok/s`** agregados), **superando incluso al SGLang anterior de 7B AWQ** (`80,8` vs `25,9 tok/s` en 1 usr y `890` vs `660 tok/s` globales) con un modelo más capaz y multimodal (visión).
* **Perfil bajo demanda `Gemma 4 26B A4B` (`--profile 26b`):** queda reservado para sesiones puntuales de 1–2 usuarios que busquen la máxima calidad (`9,64/10` en el benchmark docente) sin reiniciar LiteLLM ni Open WebUI.
* **Autocompletado (`qwen-coder-autocomplete`):** sobresaliente hasta **16 peticiones simultáneas** (`95–282 ms` de primer token y `39–259 tok/s` por usuario), suficiente para cubrir cómodamente a **20–40 desarrolladores** gracias al *debounce* de VS Code.
* **Contextos largos:** con `--swa-full-tokens-ratio 0.30` y `--mem-fraction-static 0.85`, `Gemma 4 12B` ya aloja **`32.678` tokens Full** en VRAM + **`100 GB` HiCache** en RAM (`-79 %` TTFT en hits) y convive con `665 MiB` libres; para manuales muy extensos (como MySQL 8.0, `11.990` vectores), seguir combinándolo con **RAG (`llama-embed` + Qdrant)** mantiene las respuestas en `< 1 s`.
