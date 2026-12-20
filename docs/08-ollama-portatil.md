# Ollama Portátil (Docker Compose y Comandos de Operación)

Configuración de Docker Compose con `ollama`, precarga automática (`ollama-warmup`) y `open-webui`, junto con los comandos de gestión y monitorización en servidor.

## Configuración `docker-compose.yml`

```yaml
services:
  # ============================================================================
  # 1. MOTOR DE INFERENCIA (OLLAMA)
  # ============================================================================
  ollama:
    image: ollama/ollama:latest            # Imagen oficial de Ollama con soporte CUDA
    container_name: ollama                 # Nombre fijo del contenedor para comandos y red interna
    restart: unless-stopped                # Se reinicia automáticamente salvo si se detiene manualmente
    ports:
      - "11434:11434"                      # Expone la API de Ollama al host (útil para VS Code / Continue)
    volumes:
      - /srv/ai-models:/root/.ollama       # Carpeta persistente en el host donde se almacenan los modelos:
      - OLLAMA_FLASH_ATTENTION=1           # Activa Flash Attention: acelera el cálculo y reduce el uso de VRAM
      - OLLAMA_KV_CACHE_TYPE=q8_0          # Cuantiza la caché de contexto a 8 bits     
      - OLLAMA_GPU_OVERHEAD=536870912      # Reserva 512 MB para evitar desbordamientos a RAM
      - OLLAMA_MAX_LOADED_MODELS=1         # Permite solo 1 modelo en GPU a la vez p
      - OLLAMA_KEEP_ALIVE=-1               # Mantiene el modelo cargado en VRAM de forma indefinida 
    deploy:
      resources:
        reservations:
          devices:
            - driver: nvidia               # Asigna la GPU NVIDIA  al contenedor mediante NVIDIA Container Toolkit
              count: all
              capabilities: [gpu]
    healthcheck:                           # Comprueba cada 5s si el servidor de Ollama ya responde antes de lanzar otro
      test: ["CMD", "ollama", "list"]
      interval: 5s
      timeout: 5s
      retries: 15
      start_period: 10s

  # ============================================================================
  # 2. CONTENEDOR DE AUTOMATIZACIÓN Y PRECARGA (WARMUP)
  # ============================================================================
  ollama-warmup:
    image: curlimages/curl:latest          # Imagen ultraligera con curl para llamar a la API de Ollama
    container_name: ollama-warmup
    depends_on:
      ollama:
        condition: service_healthy         # Espera a que Ollama pase el healthcheck antes de arrancar
    volumes:
      - /srv/ai-models:/models:ro          # Monta los modelos en modo solo lectura para pre-cachearlos en RAM
    restart: "no"                          # Se ejecuta una sola vez al levantar el stack y luego se detiene
    entrypoint: ["/bin/sh", "-c"]
    command:
      - |
        # Paso 1: Comprueba si los modelos existen en /srv/ai-models; solo los descarga si faltan
        echo "1/4 Verificando modelos en /srv/ai-models..."
        for MODEL in "qwen3.5:9b" "gemma4:e4b"; do
          if ! curl -sf http://ollama:11434/api/show -d "{\"name\": \"$$MODEL\"}" > /dev/null; then
            echo "Descargando $$MODEL..."
            curl -s http://ollama:11434/api/pull -d "{\"name\": \"$$MODEL\", \"stream\": false}" > /dev/null
          fi
        done

        # Paso 2: Lee los archivos binarios (blobs) para que Linux los deje en la Page Cache de los 32 GB de RAM.
        # Esto reduce el cambio entre modelos de ~20s (desde SSD) a ~2s (desde RAM).
        echo "2/4 Pre-cacheando modelos de /srv/ai-models en RAM (Page Cache)..."
        cat /models/models/blobs/sha256-* /models/blobs/sha256-* > /dev/null 2>&1 || true

        # Paso 3: Crea alias ligeros (no duplican espacio en disco) con ventana de contexto fija de 16.384 tokens
        echo "3/4 Creando alias con contexto fijo de 16384 tokens..."
        curl -s http://ollama:11434/api/create -d '{"model": "qwen3.5-16k", "from": "qwen3.5:9b", "parameters": {"num_ctx": 16384}, "stream": false}' > /dev/null
        curl -s http://ollama:11434/api/create -d '{"model": "gemma4-16k", "from": "gemma4:e4b", "parameters": {"num_ctx": 16384}, "stream": false}' > /dev/null

        # Paso 4: Carga el modelo principal en la VRAM de la RTX 5060 para primera consulta sea instantánea
        echo "4/4 Fijando qwen3.5-16k en VRAM..."
        curl -s http://ollama:11434/api/generate -d '{"model": "qwen3.5-16k", "keep_alive": -1}' > /dev/null

        echo "Listo: modelos cacheados en RAM y qwen3.5-16k residente en VRAM."

  # ============================================================================
  # 3. INTERFAZ WEB DE CHAT Y RAG (OPEN WEBUI)
  # ============================================================================
  open-webui:
    image: ghcr.io/open-webui/open-webui:main # Última versión estable de Open WebUI
    container_name: open-webui
    restart: unless-stopped
    ports:
      - "3000:8080"                        # Accesible desde el navegador en http://localhost:3000
    volumes:
      - open_webui_data:/app/backend/data  # Volumen persistente para usuarios, chats y bases RAG
    environment:
      - OLLAMA_BASE_URL=http://ollama:11434 # Conecta con el contenedor ollama por la red interna d
      - DEFAULT_MODELS=qwen3.5-16k         # Selecciona por defecto el alias con 16k de contexto e    depends_on:
      ollama:
        condition: service_healthy         # Arranca únicamente cuando Ollama está operativo

# ============================================================================
# VOLÚMENES GESTIONADOS POR DOCKER
# ============================================================================
volumes:
  open_webui_data:                         # Almacén interno de datos de Open WebUI (no se borra)
```

## Comandos de Operación y Monitorización

### 1. Gestión del stack (Docker Compose)

**Validar sintaxis YAML antes de levantar:**

```bash
docker compose config -q
```

**Levantar o actualizar el entorno en segundo plano:**

```bash
docker compose up -d
```

**Forzar recreación completa y ver la precarga en directo (sin borrar datos):**

```bash
docker compose up -d --force-recreate --remove-orphans && docker logs -f ollama-warmup
```

**Detener contenedores manteniendo volúmenes (usuarios, chats y modelos intactos):**

```bash
docker compose down
```

**Actualizar imágenes (Ollama y Open WebUI) a la última versión:**

```bash
docker compose pull && docker compose up -d
```

**2. Control de modelos y contexto (Ollama)**

**Comprobar qué modelo está cargado, reparto 100% GPU vs. CPU, contexto (16384) y tiempo (Forever):**

```bash
docker exec ollama ollama ps
```

**Listar todos los modelos y alias disponibles en /srv/ai-models:**

```bash
docker exec ollama ollama list
```

**Forzar la descarga de la VRAM de un modelo concreto:**

```bash
docker exec ollama ollama stop qwen3.5-16k
```

**Medir el tiempo exacto de carga (en segundos) desde la API:**

```bash
curl -s http://localhost:11434/api/generate -d '{"model": "qwen3.5-16k", "keep_alive": -1}' | jq '{modelo: .model, carga_seg: (.load_duration / 1e9)}'
```

**3. Monitorización de GPU (VRAM) y RAM del sistema**

**Ver estado de la RTX 5060 (VRAM ocupada/libre, temperatura y procesos):**

```bash
nvidia-smi
```

**Monitorizar VRAM y carga de GPU cada segundo en tiempo real:**

```bash
watch -n 1 nvidia-smi --query-gpu=name,memory.used,memory.free,memory.total,utilization.gpu --format=csv,noheader
```

**Comprobar la RAM usada, libre y los modelos cacheados en buff/cache:**

```bash
free -h
```

**Vaciar manualmente la caché de páginas de Linux (Page Cache) si necesitas liberar RAM al instante:**

```bash
sudo sync && echo 3 | sudo tee /proc/sys/vm/drop_caches
```

**4. Logs y diagnóstico rápido**

**Ver el progreso del contenedor de precarga (ollama-warmup):**

```bash
docker logs -f ollama-warmup
```

**Filtrar los logs de Ollama para ver tiempos de carga y ejecución en GPU:**

```bash
docker logs ollama 2>&1 | grep -E "loading model|loaded runners|load_duration"
```

**Ver consumo de CPU y RAM de cada contenedor en tiempo real:**

```bash
docker stats
```
