# Guía de Despliegue en Producción: Stack IA Local (SGLang + llama.cpp + LiteLLM + Open WebUI + SearXNG)

Esta guía recoge la arquitectura completa, la configuración real verificada y los resultados de rendimiento para desplegar una infraestructura de IA local en un servidor **2 × Intel Xeon Bronze 3204 (12 núcleos @ 1,90 GHz), 470 GiB RAM útiles, PCIe 4.0, RTX 5070 Ti 16 GB** orientada a **20-40 desarrolladores** con soporte multimodal (texto + imágenes), autocompletado en VS Code, RAG acelerado en GPU 100 % *offline* y búsqueda web privada mediante **SearXNG**.

---

## 1. Arquitectura y reparto de recursos

| Servicio | Motor / Tecnología | Función | Consumo Hardware en Producción |
| :--- | :--- | :--- | :--- |
| **`sglang-chat`** | SGLang `dev` (GPTQ INT4 G64 + Marlin + Paged Experts + HiCache) | Chat, código complejo y visión (`Gemma 4 26B A4B`). | **~12,4 GiB VRAM** (`16/128` expertos residentes + KV Cache FP8) + **~110,9 GiB RAM** (128 expertos paginados + ~93 GiB HiCache `mlock`). |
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

1. `/srv/ai-models/Gemma-4-26B-A4B-GPTQ-INT4-G64` *(carpeta del modelo GPTQ INT4 `group_size=64` para SGLang)*
2. `/srv/ai-models/qwen2.5-coder-1.5b-instruct-q4_k_m.gguf` *(archivo GGUF para `llama.cpp`)*
3. `/srv/ai-models/bge-m3-q4_k_m.gguf` *(archivo GGUF `Q4_K_M` de `gpustack/bge-m3-GGUF` para embeddings RAG en GPU mediante `llama.cpp`)*

### Descarga de modelos desde Hugging Face

Si aún no tienes los modelos en `/srv/ai-models`, crea un entorno virtual ligero con `huggingface_hub` y descárgalos con el CLI `hf` (activando `HF_XET_HIGH_PERFORMANCE=1` para acelerar la transferencia):

```bash
# 1. Crear entorno virtual e instalar huggingface_hub
python3 -m venv ~/.venv-hf
~/.venv-hf/bin/pip install --upgrade huggingface_hub

# 2. Descargar Gemma 4 26B A4B GPTQ INT4 G64 (SGLang)
HF_XET_HIGH_PERFORMANCE=1 ~/.venv-hf/bin/hf download \
  InfiniCloud/gemma-4-26B-A4B-it-GPTQ-INT4-G64 \
  --local-dir /srv/ai-models/Gemma-4-26B-A4B-GPTQ-INT4-G64

# 3. Descargar BAAI/bge-m3 Q4_K_M GGUF (Embeddings RAG en GPU con llama.cpp)
HF_XET_HIGH_PERFORMANCE=1 ~/.venv-hf/bin/hf download \
  gpustack/bge-m3-GGUF \
  bge-m3-Q4_K_M.gguf \
  --local-dir /srv/ai-models/gguf
ln -sf gguf/bge-m3-Q4_K_M.gguf /srv/ai-models/bge-m3-q4_k_m.gguf

# 4. Descargar Qwen2.5-Coder 1.5B Instruct Q4_K_M GGUF (llama.cpp)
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
      model: openai//models/Gemma-4-26B-A4B-GPTQ-INT4-G64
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
  request_timeout: 120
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
    container_name: sglang-gemma4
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
      --model-path /models/Gemma-4-26B-A4B-GPTQ-INT4-G64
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

#### 1. Servicio `sglang-chat` (`lmsysorg/sglang:dev`)
* **Red y recursos del contenedor:**
  * `ipc: host`: comparte memoria compartida del host para PyTorch/NCCL sin límites estrechos de `/dev/shm`.
  * `cap_add: [SYS_NICE]`: permite al proceso ajustar afinidad/política de memoria NUMA en el host Xeon.
  * `ulimits: memlock: -1` y `stack: 67108864`: habilita fijación ilimitada de memoria en RAM (`mlock`), imprescindible para los ~93 GiB de HiCache y los expertos paginados.
  * `volumes`: monta `/srv/ai-models` en modo solo lectura (`:ro`) y persiste `/root/.cache/sglang` en el volumen `sglang-cache` para conservar los 21 kernels CUDA JIT compilados (`sm120f`).
  * `deploy.resources.reservations.devices`: asigna 1 GPU NVIDIA al contenedor.
* **Parámetros de arranque (`sglang.launch_server`):**
  * `--model-path /models/Gemma-4-26B-A4B-GPTQ-INT4-G64`: apunta al checkpoint cuantizado en `compressed-tensors` INT4 (`group_size=64`).
  * `--quantization compressed-tensors` y `--moe-runner-backend marlin`: combina la lectura del formato `compressed-tensors` con los kernels MoE de Marlin (`CompressedTensorsWNA16MarlinMoEMethod`), compatibles con activación `gelu` de Gemma 4.
  * `--enable-paged-experts` y `--paged-experts-num-resident 16`: mantiene los **128 expertos MoE** en RAM del Xeon (`11,5 GiB`) y fija **16 expertos residentes por capa en VRAM**, trayendo los demás bajo demanda por PCIe 4.0.
  * `--enable-hierarchical-cache` y `--hicache-size 100`: extiende RadixAttention con una caché jerárquica en RAM de hasta `100 GB` (`10,35 GiB` para capas Full + `82,78 GiB` para capas SWA).
  * `--schedule-policy lpm`: prioriza peticiones con prefijo común más largo (*Longest Prefix Match*) para maximizar *cache hits* en RadixAttention/HiCache.
  * `--context-length 32768`: ventana de contexto máxima de `32K` tokens.
  * `--kv-cache-dtype fp8_e4m3`: cuantiza el KV cache en FP8 para duplicar los tokens en VRAM (`56.332` tokens Full / `45.065` tokens SWA).
  * `--mem-fraction-static 0.82`: reserva el 82 % de la GPU para pesos residentes + KV cache (`~12,4 GiB`), dejando margen para `llama-coder` (`~2,1 GiB`).
  * `--max-running-requests 8`: límite duro de peticiones concurrentes dentro del planificador de SGLang.
  * `--reasoning-parser gemma4`: separa los bloques de razonamiento de Gemma 4 en `reasoning_content`.
  * `--tool-call-parser gemma4`: habilita el *parsing* de llamadas a herramientas (*native function calling*) para integrar herramientas nativas como `search_web` y `knowledge`.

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
     - name: Gemma 4 26B (Chat / Vision)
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
* **Margen de VRAM en la RTX 5070 Ti:** con `sglang-gemma4`, `llama-coder` y `llama-embed` activos simultáneamente quedan **~189 MiB libres** (los tres servicios preasignan memoria estática). Si en cargas intensivas con Visión necesitas más margen, basta bajar `--mem-fraction-static` en `sglang-chat` de `0.82` a `0.78` para liberar `~650 MiB`.
* **Copias de seguridad:** Programa un *backup* periódico de los volúmenes Docker `postgres-data`, `qdrant-data` y `open-webui-data`.

---

## 6. Reparto real verificado en GPU y CPU/RAM

Medición obtenida sobre el servidor dual Xeon Bronze 3204 (`172.16.0.20`, RTX 5070 Ti 16 GB, `470,1 GiB` RAM) con el stack completo operativo (`sglang-chat` con `Gemma-4-26B-A4B-GPTQ-INT4-G64`, `marlin`, `paged_experts` 16/128 y HiCache de 100 GB fijado en RAM; `llama-coder` con `Qwen2.5-Coder 1.5B` Q4_K_M; `llama-embed` con `bge-m3` Q4_K_M):

### GPU (RTX 5070 Ti — `16.303 MiB` totales)

* **Usado:** `15.650 MiB` (~15,3 GiB) · **Libre:** `~189 MiB`

| Servicio / Proceso | VRAM usada | Qué tiene en GPU |
| :--- | :---: | :--- |
| **`sglang-chat`** (`sglang::scheduler` + `python3`) | **`12.460 MiB` + `278 MiB`** | `5,72 GB` pesos residentes (capas densas, visión y **16/128 expertos MoE** por capa) + `4,84 GB` KV Cache FP8 (`56,3k` tokens full / `45,0k` SWA) + `0,50 GB` CUDA graphs + overhead CUDA/Triton |
| **`llama-coder`** (`/app/llama-server`) | **`2.166 MiB`** | Modelo `Qwen2.5-Coder 1.5B` completo (`--n-gpu-layers 99`) + 16 *slots* |
| **`llama-embed`** (`/app/llama-server`) | **`510 MiB`** | Modelo `BAAI/bge-m3` `Q4_K_M` completo (`--n-gpu-layers 99`, `--embeddings --pooling cls`) + 2 *slots* de `2.048` tokens |

![Salida de nvidia-smi en el servidor con el stack completo en ejecución](./img/servidor-nvidia-smi.png)

### Estado de los contenedores (`docker ps`)

![Salida de docker ps en el servidor con el stack completo en ejecución](./img/servidor-docker-ps.png)

> *Nota sobre la captura:* `llama-embed` aparecía temporalmente como `(unhealthy)` porque heredaba el *healthcheck* por defecto de la imagen (`localhost:8080/health`) en lugar de `8081`, y no se recreó durante una indexación activa en curso. El `healthcheck` correcto (`http://localhost:8081/health`) ya está incluido en `docker-compose.yml` y pasa a `(healthy)` al recrear el contenedor.

### CPU / RAM del servidor (`470,1 GiB` totales)

| Servicio | RAM usada | % RAM | Qué tiene en RAM / CPU |
| :--- | :---: | :---: | :--- |
| **`sglang-chat`** | **`111,0 GiB`** | `23,62 %` | Repositorio completo de los **128 expertos MoE** (`11,5 GiB` paginados hacia GPU por PCIe) + **HiCache fijado con `mlock`** (`10,35 GiB` Full + `82,78 GiB` SWA) |
| **`litellm-proxy`** | `4,36 GiB` | `0,93 %` | Proxy API (4 workers) |
| **`open-webui`** | `~669 MiB` | `0,14 %` | Interfaz web + cliente RAG en reposo (`OMP_NUM_THREADS=6`) |
| **`llama-coder`** | `644,1 MiB` | `0,13 %` | Servidor HTTP + buffers |
| **`llama-embed`** | `411,5 MiB` | `0,09 %` | Servidor HTTP de embeddings (`bge-m3` Q4_K_M) |
| **`openwebui-qdrant`** | `224,5 MiB` | `0,05 %` | Base de datos vectorial |
| **`ai-postgres`** | `103,0 MiB` | `0,02 %` | Base de datos relacional |
| **`searxng`** | `96,8 MiB` | `0,02 %` | Metabuscador web privado (Granian) para Open WebUI |

> **Nota:** Con `paged_experts`, **todo el cálculo de Gemma 4 se ejecuta en la GPU** (no en la CPU); la RAM del Xeon se usa para almacenar los expertos MoE que no están en los 16 *slots* activos de VRAM y los ~93 GiB de caché KV de HiCache.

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

---

## 8. Benchmark de velocidad y concurrencia

Pruebas ejecutadas directamente contra el proxy LiteLLM (`http://localhost:4000/v1/chat/completions`, *streaming* SSE con `include_usage`) sobre el servidor en producción (`172.16.0.20`):

### A. `gemma-4-chat` (`Gemma-4-26B-A4B-GPTQ-INT4-G64`, `max_tokens=128`)

| Concurrencia | Peticiones OK | TTFT medio | Latencia total media | Velocidad por usuario (decode) | Velocidad efectiva por usuario | Throughput agregado |
| :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **1 usuario** | `1 / 1` | `0,820 s` | `3,878 s` | **`41,53 tok/s`** | `33,00 tok/s` | `32,97 tok/s` |
| **2 usuarios** | `2 / 2` | `0,617 s` | `6,586 s` | **`21,28 tok/s`** | `19,43 tok/s` | **`38,82 tok/s`** |
| **4 usuarios** | `4 / 4` | `9,520 s` | `35,953 s` | `4,80 tok/s` | `3,56 tok/s` | `14,22 tok/s` |
| **8 usuarios** | `8 / 8` | `0,749 s` | `32,238 s` | `4,03 tok/s` | `3,97 tok/s` | `31,68 tok/s` |
| **16 usuarios** | `16 / 16` | `16,943 s` *(2ª ola: `31,1 s`)* | `44,670 s` *(máx `58,4 s`)* | **`4,62 tok/s`** | `3,16 tok/s` | `35,05 tok/s` |

#### Detalle de las pruebas de 16 usuarios concurrentes (prompt de `benchmark.sh`, `346` tokens de entrada)

* **Prueba 1 — `max_tokens=128` (vía LiteLLM `:4000`, `16 / 16` OK en `58,435 s`, `2.048` tokens totales):**
  * **Métricas globales:** `TTFT` medio `16,94 s` (mín `2,16 s`, p50 `17,03 s`, p95 `31,15 s`, máx `31,16 s`) · `Decode` medio `27,73 s` · `ITL` media **`218,3 ms`** (mín `213,6 ms`, máx `226,5 ms`) · velocidad decode/usuario `4,62 tok/s` (mín `4,45`, máx `4,72`) · throughput agregado **`35,05 tok/s`**.
  * **Dos oleadas exactas** (por `--max-running-requests 8` en SGLang):
    * *Oleada 1 (8 usuarios):* TTFT `2,16–2,99 s`, decode `27,96–28,76 s` (`4,45–4,58 tok/s`), total `30,88–31,13 s`.
    * *Oleada 2 (8 usuarios en cola):* TTFT **`31,07–31,16 s`**, decode `27,13–27,31 s` (`4,69–4,72 tok/s`), total `58,19–58,43 s`.
  * **GPU:** utilización `30–53 %`, VRAM estable en `15.638 MiB` usados / `201 MiB` libres, `41–42 °C`, `47–49 W`.

* **Prueba 2 — Estrés con `benchmark.sh` (`max_tokens=2048`, límite de pared `240 s`, `0 / 16` completadas):**
  * **8 peticiones (Oleada 2, en cola de SGLang):** expiraron exactamente a los **`180,4 s`** con `[Error de conexión]: timed out` (`timeout=180` de `urllib.request.urlopen` en `benchmark.sh` mientras la oleada 1 seguía ocupando los 8 *slots*).
  * **8 peticiones (Oleada 1, activas en SGLang):** siguieron emitiendo sin errores hasta el corte de `240 s` (`rc=124`). Según la telemetría interna de SGLang (`#running-req: 8`, `#queue-req: 8 → 0`), el `gen throughput` agregado fue estable en **`27,01–27,96 tok/s`** (`~3,4–3,5 tok/s` por usuario), por lo que cada oleada de `2.048` tokens habría necesitado **`~9,5–10 min`** (~`19–20 min` para las 16 peticiones).
  * **GPU:** utilización `52–64 %`, VRAM fija en `15.638 MiB` usados / `201 MiB` libres, `43–46 °C`, `50–52 W`, `0` OOM ni errores en LiteLLM.

### B. Efecto de RadixAttention + HiCache en `gemma-4-chat` (~2.226 tokens de prefijo común)

| Estado de caché | Tokens prompt | TTFT | Latencia total (32 tokens salida) | Velocidad efectiva | Velocidad decode |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **Cold (1ª petición)** | `2.226` | `1,657 s` | `2,634 s` | `12,15 tok/s` | `31,75 tok/s` |
| **Warm (2ª petición, prefijo reutilizado)** | `2.228` | **`0,466 s`** *(-72 %)* | **`1,342 s`** *(~2× más rápida)* | `23,85 tok/s` | `35,39 tok/s` |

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

### E. Comparativa con pruebas anteriores de `benchmark.sh`: SGLang actual vs Ollama y SGLang anterior

Referencia cruzada con las mediciones previas documentadas en [`docs/02-fase-pruebas-motores.md`](../../docs/02-fase-pruebas-motores.md) y [`docs/04-informe-rendimiento-motores.md`](../../docs/04-informe-rendimiento-motores.md) sobre el mismo servidor (`172.16.0.20`, RTX 5070 Ti 16 GB) usando el mismo script `benchmark.sh`:

| Motor y modelo | VRAM / Arquitectura | 1 usr: Decode | 1 usr: TTFT | Concurrencia (8–16–30 usr) | Throughput agregado | Estabilidad bajo carga |
| :--- | :--- | :---: | :---: | :--- | :---: | :--- |
| **Ollama anterior** (`qwen2.5:7b`) | 100 % en VRAM (motor dedicado) | **`128,44 tok/s`** (`15,95 s` / `2.048` tok, ITL `7,79 ms`) | `0,0002 s` | `10 / 30` usr (`benchmark.sh`): secuencial/desigual (`46,80–112,08 tok/s` por turno) | N/A *(ejecución secuencial)* | Baja (truncamientos `1.511–1.892` tok) |
| **SGLang anterior** (`Qwen2.5-7B-Instruct-AWQ`) | 100 % en VRAM (motor dedicado) | `25,94 tok/s` (`75,07 s` / `1.947` tok, ITL `38,58 ms`) | `0,0003 s` | `10 / 30` usr (`benchmark.sh`): **`22,10–22,69 tok/s`/hilo** (`~87,7 s` / `1.991` tok) | **`~660 tok/s`** *(30 usr)* | Alta (salidas consistentes) |
| **SGLang actual** (`Gemma-4-26B-A4B-GPTQ-INT4-G64` + Marlin) | **`paged_experts` 16/128** + HiCache 100 GB (comparte 16 GB con `llama-coder` y `llama-embed`) | **`41,53 tok/s`** (`max_tokens=128`) | `0,820 s` *(warm: `0,466 s`)* | `8–16` usr: **`4,03–4,62 tok/s`/hilo** (`128` tok); `~3,4–3,5 tok/s` (`2.048` tok, 8 en cola) | **`27–39 tok/s`** *(según longitud/concurrencia)* | Sin OOM (`15.638 MiB` fijos), pero **cola/timeouts** en salidas largas masivas |

* **Por qué cambian los números frente a las pruebas previas:**
  * **En monousuario (1 usuario)**, el SGLang actual con **Gemma 4 26B A4B** es **1,6× más rápido** que el SGLang anterior con `Qwen2.5-7B-AWQ` (`41,53` vs `25,94 tok/s`), gracias a que es un modelo MoE (solo ~4B parámetros activos por token) acelerado con kernels Marlin INT4, ofreciendo además mucha mayor calidad de respuesta y visión.
  * **En alta concurrencia (8–16–30 usuarios)**, el SGLang anterior (`7B` 100 % residente en VRAM) escalaba hasta **`~660 tok/s` agregados** porque no paginaba pesos. En el stack actual, **112 de los 128 expertos MoE por capa residen en RAM del Xeon**; cuando varios usuarios simultáneos activan expertos distintos, el cuello de botella pasa a ser el ancho de banda PCIe 4.0, limitando el throughput agregado a **`~27–39 tok/s`** (por encima del modo secuencial errático de Ollama en estabilidad, pero muy lejos de un modelo 7B alojado entero en VRAM).

### F. Conclusiones operativas de velocidad y contextos largos
* **Autocompletado (`qwen-coder-autocomplete`):** sobresaliente hasta **16 peticiones simultáneas** (`95–282 ms` de primer token y `39–259 tok/s` por usuario), suficiente para cubrir cómodamente a **20–40 desarrolladores** gracias al *debounce* de VS Code.
* **Chat y código complejo (`gemma-4-chat`):** ofrece una experiencia muy fluida con **1 a 2 peticiones simultáneas** (**`21–41 tok/s`** en generación, TTFT `< 0,85 s`). Con **4–16 peticiones simultáneas**, el intercambio de expertos por PCIe baja la velocidad por usuario a **`4,0–4,7 tok/s`** (`~27–35 tok/s` agregados), y con salidas de `2.048` tokens la cola de `--max-running-requests 8` provoca *timeouts* de `180 s`. Conviene mantener `max_parallel_requests: 2` en LiteLLM y usar *system prompts* fijos para aprovechar la ganancia de **3,56× en TTFT** de RadixAttention + HiCache.
* **Contextos y respuestas largas:** priorizar **RAG** (`llama-embed` + Qdrant) frente a volcar documentos completos al prompt; subir `request_timeout` en LiteLLM (`300–600 s`) para evitar cortes en respuestas largas; si solo trabajan 1–2 usuarios con prompts >32K, se puede elevar `--context-length` (p. ej. `65536`) bajando `--max-running-requests` a `4`; y si se requieren **16–30 alumnos simultáneos con respuestas largas fluidas**, la solución es usar un modelo que quepa **100 % en VRAM sin `paged_experts`** (ej. 7B–12B cuantizado) o ampliar a una GPU de 24–32 GB VRAM.
