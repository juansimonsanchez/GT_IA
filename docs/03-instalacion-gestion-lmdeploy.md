# Guía de Instalación, Pruebas, Benchmarking y Gestión de LMDeploy en Ubuntu Server (NVIDIA RTX 5070 Ti)

Este documento detalla el procedimiento definitivo para instalar y ejecutar LMDeploy de forma nativa en Ubuntu Server, adaptado específicamente para la arquitectura Blackwell (`sm_120`) de la tarjeta gráfica NVIDIA RTX 5070 Ti, junto con el proceso de evaluación de rendimiento mediante el script `benchmark.sh` y su configuración como servicio del sistema.

## 1. Requisitos Previos e Instalación de Dependencias

Antes de crear el entorno de trabajo, instala las herramientas de compilación del sistema y asegúrate de tener los drivers de NVIDIA activos.

```bash
sudo apt-get update && sudo apt-get install -y \
    build-essential \
    cmake \
    git \
    ninja-build \
    python3-dev \
    python3-pip \
    python3-venv \
    curl
```

Verificación: Ejecuta nvidia-smi para confirmar que el controlador de la GPU y la versión de CUDA son reconocidos correctamente por el sistema operativo.

## 2. Configuración del Entorno Virtual de Python

Aísla la instalación en un entorno virtual dedicado dentro de tu directorio de trabajo (`~/LMDeploy`):

```bash
mkdir -p ~/LMDeploy && cd ~/LMDeploy
python3 -m venv venv_lmdeploy
source venv_lmdeploy/bin/activate
pip install --upgrade pip
```

Verificación: El prompt de la terminal mostrará (venv_lmdeploy) al inicio de la línea.

## 3. Instalación de LMDeploy y PyTorch Compatible con Blackwell (sm_120)

> **Nota crítica sobre el orden de instalación:** Si instalas `lmdeploy` después de PyTorch Nightly, `pip` reemplazará automáticamente tu versión de PyTorch por una versión estándar de PyPI sin soporte para `sm_120`. Por ello, primero se instala LMDeploy y después se sobrescribe PyTorch con la versión Nightly para CUDA 12.8 (`cu128`).

### Paso 3.1: Instalar LMDeploy

```bash
pip install lmdeploy
```

### Paso 3.2: Sobrescribir PyTorch con soporte nativo para sm_120 (CUDA 12.8 Nightly)

```bash
pip install --upgrade --pre torch torchvision torchaudio triton --index-url https://download.pytorch.org/whl/nightly/cu128
```

### Paso 3.3: Verificar soporte de arquitectura y ausencia de bloqueos JIT

> **Importante:** No utilices la variable `CUDA_FORCE_PTX_JIT=1`, ya que obliga al driver a ignorar los binarios nativos `sm_120` ya incluidos en `cu128` y provoca el fallo `cudaErrorNoKernelImageForDevice`.

```bash
unset CUDA_FORCE_PTX_JIT
python3 -c "import torch; print('Arquitecturas:', torch.cuda.get_arch_list()); print('Test GPU:', torch.ones(1).cuda())"
```

Verificación: Debe mostrar 'sm_120' en la lista de arquitecturas y devolver tensor([1.], device='cuda:0').

*(Si en el futuro necesitas actualizar LMDeploy sin que toque PyTorch, ejecuta siempre `pip install --no-deps --upgrade lmdeploy`).*

## 4. Cómo Arrancar LMDeploy

### 1. Activar el entorno y configurar la memoria CUDA:

```bash
cd ~/LMDeploy
source venv_lmdeploy/bin/activate
unset CUDA_FORCE_PTX_JIT
export PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True
```

### 2. Lanzar el servidor API compatible con OpenAI:

```bash
python3 -m lmdeploy serve api_server Qwen/Qwen2.5-7B-Instruct-AWQ \
    --server-name 0.0.0.0 \
    --server-port 23333 \
    --backend pytorch \
    --model-format awq \
    --cache-max-entry-count 0.85 \
    --session-len 8192 \
    --trust-remote-code
```

Verificación: Los registros mostrarán la carga del modelo y confirmarán que el servidor Uvicorn está escuchando en http://0.0.0.0:23333.

## 5. Pruebas de Rendimiento y Benchmarking (benchmark.sh)

El servidor de LMDeploy expone una API 100% compatible con OpenAI en el puerto `23333` y soporta streaming SSE (`stream: True`) y métricas de uso (`stream_options: {"include_usage": True}`), por lo que es totalmente compatible con el script `benchmark.sh`.

### 1. Prueba rápida de conectividad (curl):

Desde otra terminal, verifica que el endpoint responde:

```bash
curl -X 'POST' \
  'http://localhost:23333/v1/chat/completions' \
  -H 'accept: application/json' \
  -H 'Content-Type: application/json' \ls
  -d '{
  "model": "Qwen/Qwen2.5-7B-Instruct-AWQ",
  "messages": [{"role": "user", "content": "Hola, preséntate brevemente."}],
  "max_tokens": 100
}'
```

### 2. Ejecución del script benchmark.sh (Prueba individual):

Otorga permisos de ejecución al script y lánzalo apuntando al puerto `23333` de LMDeploy:

```bash
chmod +x benchmark.sh
./benchmark.sh http://localhost:23333/v1 Qwen/Qwen2.5-7B-Instruct-AWQ
```

Métricas obtenidas:

- Tokens de entrada (Prompt) y Tokens generados (Salida) (hasta 2048 tokens).
- Latencia al 1er Token (TTFT) en segundos.
- Inter-Token Latency (ITL media) en milisegundos.
- Velocidad de generación (TPS) en tokens/segundo.
### 3. Prueba de estrés y concurrencia (Múltiples usuarios simultáneos):

Para evaluar cómo gestiona LMDeploy múltiples peticiones paralelas en la RTX 5070 Ti (por ejemplo, 4 peticiones concurrentes):

```bash
seq 1 4 | xargs -n1 -P4 -I{} ./benchmark.sh http://localhost:23333/v1 Qwen/Qwen2.5-7B-Instruct-AWQ
```

## 6. Configuración como Servicio del Sistema (systemd) y Gestión

Si deseas que LMDeploy se ejecute en segundo plano o alternarlo con otros motores (como vLLM o contenedores Docker):

### 1. Crear el archivo de servicio:

```bash
sudo nano /etc/systemd/system/lmdeploy.service
```

Contenido del archivo (ajustado sin CUDA_FORCE_PTX_JIT):

```ini
[Unit]
Description=LMDeploy OpenAI Compatible API Server
After=network.target nvidia-persistenced.service

[Service]
Type=simple
User=usuario
Group=usuario

WorkingDirectory=/home/usuario/LMDeploy
Environment="PATH=/home/usuario/LMDeploy/venv_lmdeploy/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
Environment="PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True"

ExecStart=/home/usuario/LMDeploy/venv_lmdeploy/bin/python3 -m lmdeploy serve api_server Qwen/Qwen2.5-7B-Instruct-AWQ \
    --server-name 0.0.0.0 \
    --server-port 23333 \
    --backend pytorch \
    --model-format awq \
    --cache-max-entry-count 0.85 \
    --session-len 8192 \
    --trust-remote-code
    --tool-call-parser qwen

Restart=always
RestartSec=10
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
```

### 2. Comandos de gestión operativa:

- Si corre en primer plano (interactivo): Pulsa `Ctrl + C` en la terminal para detener el servidor y liberar toda la VRAM.
- Recargar y habilitar el servicio en systemd:

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now lmdeploy.service
```

- Detener temporalmente (para liberar los 16 GB de VRAM y usar Docker u otro motor):

```bash
sudo systemctl stop lmdeploy.service
```

- Arrancar de nuevo el servicio:

```bash
sudo systemctl start lmdeploy.service
```

- Ver estado y logs en tiempo real:

```bash
sudo systemctl status lmdeploy.service
sudo journalctl -u lmdeploy.service -f
```

- Ver detener e inhabilitar reinicio:

```bash
sudo systemctl disable --now lmdeploy.service
```
