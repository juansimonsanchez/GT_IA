# Guía de Despliegue en Producción: Stack IA Local (SGLang + llama.cpp + LiteLLM + Open WebUI + SearXNG)

Esta guía recoge la arquitectura completa, la configuración real verificada y los resultados de rendimiento para desplegar una infraestructura de IA local en un servidor **Xeon (1 procesador, 470 GiB RAM útiles, PCIe 4.0, RTX 5070 Ti 16 GB)** orientada a **20-40 desarrolladores** con soporte multimodal (texto + imágenes), autocompletado en VS Code, RAG con inferencia 100 % *offline* y búsqueda web privada mediante **SearXNG**.

---

## 1. Arquitectura y reparto de recursos

| Servicio | Motor / Tecnología | Función | Consumo Hardware en Producción |
| :--- | :--- | :--- | :--- |
| **`sglang-chat`** | SGLang `dev` (GPTQ INT4 G64 + Marlin + Paged Experts + HiCache) | Chat, código complejo y visión (`Gemma 4 26B A4B`). | **~12,4 GiB VRAM** (`16/128` expertos residentes + KV Cache FP8) + **~110,9 GiB RAM** (128 expertos paginados + ~93 GiB HiCache `mlock`). |
| **`llama-autocomplete`** | `llama.cpp` server (GGUF Q4_K_M) | Autocompletado FIM en VS Code (`Qwen2.5-Coder 1.5B`). | **~2,1 GiB VRAM** (`2.154 MiB`, 16 *slots* paralelos de 2048 tokens) + **~343 MiB RAM**. |
| **`litellm`** | LiteLLM Proxy | API Gateway único, claves por usuario, límites y métricas. | **CPU + ~4,15 GiB RAM** (4 *workers*). |
| **`open-webui`** | Open WebUI + `bge-m3` | Interfaz web de chat y motor RAG en CPU. | **CPU Xeon + ~1,03 GiB RAM** (0 GB VRAM). |
| **`postgres-db`** | PostgreSQL 16 | Datos relacionales de LiteLLM y Open WebUI (sin bloqueos). | **CPU + ~97 MiB RAM**. |
| **`qdrant`** | Qdrant Vector DB | Base de datos vectorial para documentos RAG. | **CPU + ~60 MiB RAM** (según volumen de docs). |
| **`searxng`** | SearXNG (`docker.io/searxng/searxng:latest`, Granian) | Metabuscador web privado en formato JSON para Open WebUI. | **CPU + ~97 MiB RAM** (0 GB VRAM). |

---

## 2. Preparación de carpetas y modelos en `/srv/ai-models`

Crea un directorio para el despliegue (por ejemplo, `~/SGlang-llama`) y verifica que los tres modelos locales estén descargados en `/srv/ai-models` con estos nombres exactos:

1. `/srv/ai-models/Gemma-4-26B-A4B-GPTQ-INT4-G64` *(carpeta del modelo GPTQ INT4 `group_size=64` para SGLang)*
2. `/srv/ai-models/qwen2.5-coder-1.5b-instruct-q4_k_m.gguf` *(archivo GGUF para `llama.cpp`)*
3. `/srv/ai-models/bge-m3` *(carpeta del modelo `BAAI/bge-m3` para RAG en CPU)*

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

# 3. Descargar BAAI/bge-m3 (Embeddings RAG en Open WebUI)
HF_XET_HIGH_PERFORMANCE=1 ~/.venv-hf/bin/hf download \
  BAAI/bge-m3 \
  --local-dir /srv/ai-models/bge-m3

# 4. Descargar Qwen2.5-Coder 1.5B Instruct Q4_K_M GGUF (llama.cpp)
HF_XET_HIGH_PERFORMANCE=1 ~/.venv-hf/bin/hf download \
  Qwen/Qwen2.5-Coder-1.5B-Instruct-GGUF \
  qwen2.5-coder-1.5b-instruct-q4_k_m.gguf \
  --local-dir /srv/ai-models
```

*(Nota: Si ya tienes `Qwen2.5-Coder-1.5B-Instruct-Q4_K_M.gguf` en `/srv/ai-models/gguf/`, basta con crear un enlace simbólico relativo para que sea accesible dentro del contenedor en `/models`:)*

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
      - RAG_EMBEDDING_ENGINE=
      - RAG_EMBEDDING_MODEL=/models/bge-m3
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

#### 3. Servicios `postgres-db`, `qdrant` y `searxng`
* `postgres-db` (`postgres:16-alpine`): almacena usuarios, claves virtuales y métricas de LiteLLM (base `litellm`) y usuarios/historiales de Open WebUI (base `openwebui`, creada automáticamente al inicio mediante `./init-db.sh`).
* `qdrant` (`qdrant/qdrant:latest`): base de datos vectorial persistida en `qdrant-data` para indexar documentos de RAG sin consumir VRAM.
* `searxng` (`docker.io/searxng/searxng:latest`): metabuscador web privado (servidor Granian) accesible internamente por Open WebUI en `http://searxng:8080`.
  * El puerto se publica solo en `127.0.0.1:8080:8080` para pruebas y diagnóstico local desde el propio servidor sin exponerlo a la LAN.
  * Monta `./searxng/settings.yml` en modo solo lectura (`:ro`) con formato `json` habilitado y `limiter: false`, recibe `SEARXNG_SECRET` desde `.env` y ejecuta el contenedor con `cap_drop: [ALL]` añadiendo únicamente `CHOWN`, `SETGID` y `SETUID`.

#### 4. Servicio `litellm` (`ghcr.io/berriai/litellm:main-latest`)
* Expone el puerto `4000` como puerta de enlace única (`/v1/chat/completions` y UI en `/ui`).
* `--num_workers 4`: levanta 4 *workers* HTTP en paralelo.
* `INTERNAL_API_KEY`: inyectada al entorno para que `litellm_config.yaml` la resuelva mediante `os.environ/INTERNAL_API_KEY`.
* `STORE_MODEL_IN_DB=True`: permite gestionar modelos y claves virtuales desde la UI; si se cambia la ruta de un modelo en `litellm_config.yaml`, conviene reiniciar el servicio (y actualizar/limpiar en la UI si persistió un alias anterior).

#### 5. Servicio `open-webui` (`ghcr.io/open-webui/open-webui:main`)
* Expone la interfaz web en el puerto `3000` (mapeado al `8080` interno) apuntando a `http://litellm:4000/v1` con `ENABLE_OLLAMA_API=False`.
* `DEVICE_TYPE=cpu`, `RAG_EMBEDDING_ENGINE=` y `RAG_EMBEDDING_MODEL=/models/bge-m3`: ejecuta los embeddings de RAG íntegramente en la CPU Xeon sin gastar VRAM.
* `HF_HUB_OFFLINE=1`: garantiza operación 100 % *offline* para los modelos locales sin intentar descargas desde Hugging Face.
* Variables de búsqueda web con SearXNG: `ENABLE_WEB_SEARCH=True`, `WEB_SEARCH_ENGINE=searxng`, `SEARXNG_QUERY_URL=http://searxng:8080/search?q=<query>`, `WEB_SEARCH_RESULT_COUNT=5` y `WEB_SEARCH_CONCURRENT_REQUESTS=10`.
  * *Nota sobre `PersistentConfig`:* en una base de datos PostgreSQL existente donde ya existan las filas `web.search.*` en la tabla `config`, Open WebUI prioriza la BD sobre las variables de entorno; hay que ajustarlas desde **Admin Panel > Settings > Web Search** o borrar esas 5 filas antes de recrear `open-webui` para que vuelva a leerlas desde el entorno.

#### 6. Volúmenes persistentes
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
     * Configura **`Chunk Size: 2000`**, **`Chunk Overlap: 200`** y **`Embedding Batch Size: 32`** (aprovecha mejor los núcleos Xeon que el valor por defecto `1`).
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
* **Subidas de PDF grandes y reinicios de Open WebUI:** `BAAI/bge-m3` es un modelo grande (**568M de parámetros**) que se ejecuta en CPU (para no quitar VRAM a Gemma 4 y Qwen Coder). Incluso usando ~11 de los 12 núcleos Xeon (`~1094 %` CPU), procesar un fragmento largo (~500 tokens con `chunk_size: 2000`) le lleva ~0,2–0,4 s de media:
  * **Un PDF normal de 50 páginas** (~60 fragmentos) tarda **~15–20 segundos**.
  * **Un manual completo como `refman-8.0-en.pdf`** (MySQL 8.0, **~7.000 páginas / 16,77 MB de texto puro**, equivalente a unos 20–25 libros juntos → **~9.000–10.000 fragmentos** de ~500 tokens) tarda entre **30 y 50 minutos** en CPU.
  * **Solo se indexa una vez:** cuando termina y se guarda en Qdrant, las búsquedas RAG en el chat son instantáneas (milisegundos) y persisten aunque se reinicie el servidor.
  * **No reinicies `open-webui`** mientras haya archivos en estado `pending`, ya que Open WebUI no reanuda automáticamente trabajos interrumpidos tras un reinicio (habría que limpiar la fila `pending` en PostgreSQL y el fichero en `/app/backend/data/uploads/`).
* **Copias de seguridad:** Programa un *backup* periódico de los volúmenes Docker `postgres-data`, `qdrant-data` y `open-webui-data`.

---

## 6. Reparto real verificado en GPU y CPU/RAM

Medición obtenida sobre el servidor Xeon (`172.16.0.20`, RTX 5070 Ti 16 GB, `470,1 GiB` RAM) con el stack completo operativo (`sglang-chat` con `Gemma-4-26B-A4B-GPTQ-INT4-G64`, `marlin`, `paged_experts` 16/128 y HiCache de 100 GB fijado en RAM; `llama-coder` con `Qwen2.5-Coder 1.5B` Q4_K_M):

### GPU (RTX 5070 Ti — `16.303 MiB` totales)

* **Usado:** `15.121 MiB` (~14,8 GiB) · **Libre:** `719 MiB`

| Servicio / Proceso | VRAM usada | Qué tiene en GPU |
| :--- | :---: | :--- |
| **`sglang-chat`** (`sglang::scheduler` + `python3`) | **`12.458 MiB` + `278 MiB`** | `5,72 GB` pesos residentes (capas densas, visión y **16/128 expertos MoE** por capa) + `4,84 GB` KV Cache FP8 (`56,3k` tokens full / `45,0k` SWA) + `0,50 GB` CUDA graphs + overhead CUDA/Triton |
| **`llama-coder`** (`/app/llama-server`) | **`2.154 MiB`** | Modelo `Qwen2.5-Coder 1.5B` completo (`--n-gpu-layers 99`) + 16 *slots* |

### CPU / RAM del servidor (`470,1 GiB` totales)

| Servicio | RAM usada | % RAM | Qué tiene en RAM / CPU |
| :--- | :---: | :---: | :--- |
| **`sglang-chat`** | **`110,9 GiB`** | `23,60 %` | Repositorio completo de los **128 expertos MoE** (`11,5 GiB` paginados hacia GPU por PCIe) + **HiCache fijado con `mlock`** (`10,35 GiB` Full + `82,78 GiB` SWA) |
| **`litellm-proxy`** | `4,15 GiB` | `0,88 %` | Proxy API (4 workers) |
| **`open-webui`** | `1,03 GiB` | `0,22 %` | Interfaz web + motor RAG en CPU (`bge-m3`) |
| **`llama-coder`** | `343,1 MiB` | `0,07 %` | Servidor HTTP + buffers |
| **`ai-postgres`** | `96,7 MiB` | `0,02 %` | Base de datos relacional |
| **`searxng`** | `~97 MiB` | `0,02 %` | Metabuscador web privado (Granian) para Open WebUI |
| **`openwebui-qdrant`** | `60,4 MiB` | `0,01 %` | Base de datos vectorial |

> **Nota:** Con `paged_experts`, **todo el cálculo de Gemma 4 se ejecuta en la GPU** (no en la CPU); la RAM del Xeon se usa para almacenar los expertos MoE que no están en los 16 *slots* activos de VRAM y los ~93 GiB de caché KV de HiCache.

### Comandos rápidos de monitorización

```bash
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

### D. Conclusiones operativas de velocidad
* **Autocompletado (`qwen-coder-autocomplete`):** sobresaliente hasta **16 peticiones simultáneas** (`95–282 ms` de primer token y `39–259 tok/s` por usuario), suficiente para cubrir cómodamente a **20–40 desarrolladores** gracias al *debounce* de VS Code.
* **Chat y código complejo (`gemma-4-chat`):** ofrece una experiencia muy fluida con **1 a 2 peticiones simultáneas** (**`21–41 tok/s`** en generación, TTFT `< 0,85 s`). Al subir a **4–8 peticiones simultáneas** con contextos dispares, el límite de `16` expertos residentes por capa provoca mayor intercambio de expertos por PCIe desde RAM y baja a **`4–5 tok/s`** por usuario (manteniendo ~`31,7 tok/s` agregados en 8 hilos). Por ello conviene mantener `max_parallel_requests: 2` en LiteLLM y usar *system prompts* fijos para aprovechar la ganancia de **3,56× en TTFT** de RadixAttention + HiCache.
