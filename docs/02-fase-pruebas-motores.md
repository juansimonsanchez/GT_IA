# FASE DE PRUEBAS DE MOTORES

![Imagen 1](img/02-fase-pruebas-motores-img1.png)

## 1. Conexión al servidor

ssh usuario@172.16.0.20

Contraseña: <TU_CONTRASENA>

Se ha creado las carpetas donde se almacenan los modelos

```bash
sudo mkdir -p /srv/ai-models/{ollama,hf_cache,gguf}
```

Se han asignado permisos:

```bash
sudo chmod -R 777 /srv/ai-models
```

En /home/usuario tenemos dos carpetas llamadas Ollama y vLLM en estas carpetas tenemos los docker-compose para levantar a modo de prueba OpenWebUI con Ollama o vLLM. No hay persistencia de datos, ahora mismo sirve para levantar un motor u otro y hacer pruebas de rendimiento.

He descargado qwen2.5:7b (modelo pensado para codificación, sistemas operativos, …) para probar los motores Ollama y vLLM, y ver cuál da mejor rendimiento. Por ahora me decanto por vLLM

He añadido otra carpeta para hacer pruebas también con SGLang, otro motor que admite concurrencia de peticiones y utilizado en producción. Ollama está pensado para un usuario.

## 2. OpenwebUI + Ollama

```
# para ver contenedores actuales y ver el motor activo
sudo docker ps 
```

![Imagen 2](img/02-fase-pruebas-motores-img2.png)

Desde la carpeta /home/usuario/ollama

```
# levantar openwebui + Ollama - antes parar otra configuración
sudo docker compose up -d 

# parar openwebui + ollama
sudo docker compose down 

# Para ver datos de la tarjeta gráfica
sudo docker run --rm --gpus all nvidia/cuda:12.6.0-base-ubuntu22.04 nvidia-smi
```

Ver logs de un contenedor:

```bash
docker logs -f ollama-backend
```

Importante: Con Ollama si se quieren probar otros modelos se pueden descargar desde la misma interfaz de openwebui. La primera vez que se carga un modelo en la tarjeta gráfica suele tardar unos minutos

![Imagen 3](img/02-fase-pruebas-motores-img3.png)

Ollama no necesita reservar memoria de la tarjeta gráfica por lo que permite modelos más grandes pero con el riesgo de quedarse sin memoria. Si se produce esa circunstancia empieza a utilizar la memoria RAM y la velocidad cae en picado

## 3. OpenwebUI + vLLM

```
# para ver contenedores actuales
# de esta forma podemos saber el motor activo 
sudo docker ps 
```

![Imagen 4](img/02-fase-pruebas-motores-img4.png)

Desde la carpeta  /home/usuario/vLLM

```
# levantar openwebui + vLLM - antes parar otra configuración
sudo docker compose up -d 

# parar openwebui + vLLM
sudo docker compose down 

# Para ver datos de la tarjeta gráfica
sudo docker run --rm --gpus all nvidia/cuda:12.6.0-base-ubuntu22.04 nvidia-smi
```

![Imagen 5](img/02-fase-pruebas-motores-img5.png)

Importante: Descargar y cargar modelos se hace de forma automática  (desde Hugging Face Hub) modificando el docker-compose.yml: `--model Qwen/Qwen3.5-9B`

vLLM lo descargará automáticamente y lo guardará en /srv/ai-models/huggingface.

## 4. OpenwebUI + LMDeploy

La imposibilidad de desplegar LMDeploy mediante contenedores Docker en la NVIDIA RTX 5070 Ti se debió a una cadena de incompatibilidades a nivel de binarios CUDA y gestión de paquetes con la arquitectura Blackwell (sm_120):

- Incompatibilidad de las imágenes precompiladas (openmmlab/lmdeploy): La imagen oficial de Docker trae preinstalada una versión de PyTorch y extensiones en C++/CUDA compiladas únicamente hasta la arquitectura Hopper (sm_90). Al arrancar en una RTX 5070 Ti (sm_120), el chequeo inicial de hardware (base.py:54) fallaba inmediatamente con el error AcceleratorError: CUDA error: no kernel image is available for execution on the device (cudaErrorNoKernelImageForDevice), matando el subproceso del motor (RPCServerDeadError: PyTorch ZMQ engine process is not alive).
- Sobrescritura silenciosa de dependencias por parte de pip: Al intentar construir un Dockerfile personalizado partiendo de imágenes base estándar e ejecutando pip install lmdeploy, el gestor de paquetes leía los requisitos estrictos de LMDeploy, desinstalaba cualquier versión reciente de PyTorch y forzaba la descarga de la versión estándar de PyPI (sin soporte para sm_120).
- Bloqueo inducido por la variable CUDA_FORCE_PTX_JIT=1: En los intentos de forzar la compilación al vuelo (JIT) dentro del contenedor mediante CUDA_FORCE_PTX_JIT=1, el driver de NVIDIA ignoraba los binarios nativos (cubin/sass) de sm_120 incluidos en las versiones preliminares de PyTorch (cu128 Nightly) e intentaba compilar código PTX inexistente para operaciones básicas de tensores, reproduciendo exactamente el mismo error cudaErrorNoKernelImageForDevice.
- Complejidad y fallos al compilar desde código fuente en Docker: Intentar recompilar todos los kernels de LMDeploy desde cero (cmake / ninja con -DCMAKE_CUDA_ARCHITECTURES="120") dentro de la fase docker build fallaba por conflictos entre las herramientas de compilación de la imagen base y las cabeceras de CUDA necesarias para Blackwell.

Pasar a una instalación nativa en Ubuntu Server mediante un entorno virtual (venv_lmdeploy) permitió controlar el orden exacto de los paquetes (instalar primero lmdeploy y sobrescribir después PyTorch con la rama Nightly cu128 que incluye soporte nativo sm_120) y prescindir de la variable CUDA_FORCE_PTX_JIT, logrando que el motor arrancase limpiamente contra los drivers del anfitrión.

Ver el documento Proceso de Instalación, pruebas y gestión de LMDeploy.

## 5. Pruebas del motor

### 5.1. Archivo de benchmark.sh

Básicamente, el script actúa como un "cliente auditor" que somete a tu tarjeta gráfica a un esfuerzo medido para analizar su capacidad de respuesta. Esto es exactamente lo que hace a nivel interno:

- Valida los requisitos y recibe parámetros: Comprueba que tienes instalado python3 y curl en tu máquina. Acepta como parámetros la URL del servidor, el nombre exacto del modelo y una clave API (si fuera necesaria).
- Envía una carga de trabajo pesada (El Prompt): Contiene un texto predefinido muy exigente que pide al modelo que actúe como un arquitecto de sistemas operativos. Le obliga a generar una respuesta compleja que incluye análisis matemáticos sobre memoria virtual, explicación detallada de tablas de páginas invertidas y la programación de una implementación funcional en código C.
- Ejecuta telemetría en tiempo real (Streaming): Utiliza un bloque de código en Python integrado para hacer una petición HTTP estructurada en JSON (model, messages, max_tokens: 2048, temperature: 0.0). Fuerza que la respuesta se entregue en flujo continuo configurando stream: True y activando la recolección de estadísticas con stream_options: {"include_usage": True}.
- Intercepta y cronometra los paquetes de red: Según van llegando los eventos *Server-Sent Events* (SSE) que contienen el texto, el script separa los fragmentos (distinguiendo entre contenido normal y tokens de razonamiento) y cronometra el momento exacto en el que llega cada uno.
- Calcula y formatea las métricas críticas: Al finalizar, procesa los tiempos y muestra un cuadro resumen en la terminal con los indicadores de rendimiento de tu hardware:
  - Tokens de entrada y salida: El recuento exacto reportado por el servidor.
  - Latencia al 1er Token (TTFT): El tiempo que tarda el motor en procesar el prefijo y generar el primer token útil.
  - Inter-Token Latency (ITL media): El tiempo medio que transcurre entre token y token, lo que define si el texto se verá fluido en la pantalla del usuario.
  - Velocidad de generación (TPS): El *throughput* final o la cantidad de tokens por segundo que tu GPU ha sido capaz de entregar.

En resumen, automatiza la tarea de enviar un problema complejo a la IA, audita a nivel de red la velocidad a la que el servidor devuelve la solución y formatea los resultados, permitiendo combinarlo con comandos como xargs para someter al sistema a simulaciones de decenas de usuarios simultáneos.

Existe un archivo llamado [benchmark.sh](http://benchmark.sh) que ejecuta una consulta desde la consola, aquí se ve un ejemplo.

![Imagen 6](img/02-fase-pruebas-motores-img6.png)

1. Métricas de contexto y carga

- Tokens de entrada (Prompt: 342 tokens): Longitud del texto procesado durante la fase de *prefill* inicial.
- Tokens generados (Salida: 2048 tokens): La generación alcanzó exactamente el límite fijado (`max_tokens: 2048`). Significa que la respuesta no terminó de forma natural con un token de fin de secuencia (`<end_of_turn>` / `eos`), sino que fue cortada por el tope configurado.
- Chunks recibidos (Razonamiento: 0 | Contenido: 2048): Confirma que el modelo emite texto instructivo directo y no utiliza etiquetas internas separadas de pensamiento (CoT en streaming) como hacen modelos tipo DeepSeek-R1.

2. Eficiencia temporal y latencia

- Latencia al 1er Token (TTFT: 0.0548 s / ~55 ms):
  - Mide el tiempo desde el envío HTTP hasta que el motor calculó el *prefill* del prompt y devolvió el primer token.
  - 55 ms es prácticamente instantáneo para un usuario. Demuestra que el procesado del KV Cache inicial en vLLM es inmediato para prompts de tamaño moderado.
- Inter-Token Latency (ITL media: 9.02 ms):
  - Es el tiempo que transcurre entre cada token individual durante la fase de *decoding* continua.
  - Por debajo de 50 ms la lectura en pantalla se percibe completamente fluida e instantánea (la velocidad de lectura humana habitual ronda los 200–250 ms por palabra). A 9 ms el texto "vuela".

3. Rendimiento global (Throughput)

- Velocidad de generación (110.88 tokens/s):
  - Generar a 111 tok/s para una salida completa de 2048 tokens indica que el modelo está completamente alojado en la VRAM de la GPU y operando con un ancho de banda de memoria óptimo.
  - No hay cuellos de botella por descarga a CPU (*offloading* por PCIe) ni problemas de contención de memoria en el servidor vLLM.
- Tiempo total (18.52 s): El modelo redactó el equivalente a ~1500 palabras técnicas densas en menos de 19 segundos.

Para lanzar, varias peticiones en paralelo se puede hacer de la siguiente forma:

```bash
seq 4 | xargs -P 4 -I {} ./benchmark.sh "http://172.16.0.20:8000/v1" "google/gemma-4-e4b-it"
```

Consulta realizada

```
Actúa como un arquitecto sénior de sistemas operativos y sistemas distribuidos. Realiza un análisis exhaustivo y técnico comparando dos estrategias críticas de memoria virtual:
1. Paginación multinivel tradicional (ej. x86-64 con 4 o 5 niveles) asistida por TLB de múltiples niveles (L1i, L1d, L2/STLB).
2. Tablas de páginas invertidas (Inverted Page Tables / Hashed Page Tables) como las usadas históricamente en arquitecturas PowerPC o IA-64.

Tu respuesta debe incluir obligatoriamente:
- Análisis matemático paso a paso del overhead de memoria de cada enfoque dado un espacio de direcciones de 48 bits, páginas de 4 KiB y 64 GiB de RAM física.
- El ciclo de vida exacto de una traducción (TLB hit, TLB miss, page table walk y page fault)detallando registros de control e interrupciones hardware.
- El impacto del TLB shootdown en sistemas multicore/NUMA bajo alta concurrencia, analizando el rol de las IPIs (Inter-Processor Interrupts).
- Una implementación funcional y robusta en C (con estructuras, manejo de colisiones por encadenamiento y simulación de TLB asociativa de 4 vías con política LRU) que demuestre la resolución de direcciones para una tabla invertida.
```

### 5.2. Pruebas unitarias

Todas las pruebas se están realizando con el mismo modelo de IA o similar, qwen2.5:7b para Ollama y Qwen/Qwen2.5-7B-Instruct-AWQ para los demás

### 5.2.1. Prueba unitaria de Ollama

./benchmark.sh http://localhost:11434/v1 qwen2.5:7b #Ollama

```bash
./benchmark.sh http://localhost:11434/v1 qwen2.5:7b
======================================================================
                  BENCHMARK DE RENDIMIENTO LLM                       
======================================================================
Endpoint : http://localhost:11434/v1
Modelo   : qwen2.5:7b
Max Tok  : 2048
Modo     : Streaming (SSE)
======================================================================
Iniciando stream y registrando telemetría...
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.0002s
Tiempo neto de decodificación   : 15.9450s
Tiempo total de ejecución       : 15.9452s
Inter-Token Latency (ITL media)  : 7.79ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 128.44 tokens/s
======================================================================
```

### 5.2.2. Prueba unitaria de SGlang

```bash
./benchmark.sh http://localhost:30000/v1 Qwen/Qwen2.5-7B-Instruct-AWQ
======================================================================
                  BENCHMARK DE RENDIMIENTO LLM                       
======================================================================
Endpoint : http://localhost:30000/v1
Modelo   : Qwen/Qwen2.5-7B-Instruct-AWQ
Max Tok  : 2048
Modo     : Streaming (SSE)
======================================================================
Iniciando stream y registrando telemetría...
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1947
Chunks recibidos                 : 1946 (Razonamiento: 0 | Contenido: 1946)
Latencia al 1er Token (TTFT)     : 0.0003s
Tiempo neto de decodificación   : 75.0700s
Tiempo total de ejecución       : 75.0703s
Inter-Token Latency (ITL media)  : 38.58ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 25.94 tokens/s
======================================================================
```

### 5.2.3. Prueba unitaria con vLLM

```bash
./benchmark.sh http://localhost:8000/v1 Qwen/Qwen2.5-7B-Instruct-AWQ  
======================================================================
                  BENCHMARK DE RENDIMIENTO LLM                       
======================================================================
Endpoint : http://localhost:8000/v1
Modelo   : Qwen/Qwen2.5-7B-Instruct-AWQ
Max Tok  : 2048
Modo     : Streaming (SSE)
======================================================================
Iniciando stream y registrando telemetría...
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 149.8461s
Tiempo neto de decodificación   : 71.6421s
Tiempo total de ejecución       : 221.4882s
Inter-Token Latency (ITL media)  : 35.00ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 28.59 tokens/s
======================================================================
```

### 5.2.4. Prueba unitaria con LMDeploy

```text
======================================================================
                  BENCHMARK DE RENDIMIENTO LLM                       
======================================================================
Endpoint : http://localhost:23333/v1
Modelo   : Qwen/Qwen2.5-7B-Instruct-AWQ
Max Tok  : 2048
Modo     : Streaming (SSE)
======================================================================
Iniciando stream y registrando telemetría...
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 365
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.1114s
Tiempo neto de decodificación   : 21.5142s
Tiempo total de ejecución       : 21.6256s
Inter-Token Latency (ITL media)  : 10.51ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 95.19 tokens/s
======================================================================
```

### 5.2.5. Prueba unitaria con TensorLLM

```text
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.3241s
Tiempo neto de decodificación   : 23.4781s
Tiempo total de ejecución       : 23.8022s
Inter-Token Latency (ITL media)  : 11.47ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 87.23 tokens/s
======================================================================
```

### 5.3. Pruebas de concurrencia (simular múltiples peticiones)

### 5.3.1. Prueba de concurrencia con OLLAMA

# Lanzar 10/30 peticiones en paralelo contra OLLAMA

seq 10 | xargs -n 1 -P 10 ./benchmark.sh http://localhost:11434/v1 qwen2.5:7b

```text
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1577
Chunks recibidos                 : 1576 (Razonamiento: 0 | Contenido: 1576)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 19.5990s
Tiempo total de ejecución       : 19.5991s
Inter-Token Latency (ITL media)  : 12.44ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 80.46 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1767
Chunks recibidos                 : 1766 (Razonamiento: 0 | Contenido: 1766)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 37.7544s
Tiempo total de ejecución       : 37.7546s
Inter-Token Latency (ITL media)  : 21.38ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 46.80 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1876
Chunks recibidos                 : 1875 (Razonamiento: 0 | Contenido: 1875)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 23.7219s
Tiempo total de ejecución       : 23.7220s
Inter-Token Latency (ITL media)  : 12.65ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 79.08 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1894
Chunks recibidos                 : 1893 (Razonamiento: 0 | Contenido: 1893)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 39.7488s
Tiempo total de ejecución       : 39.7489s
Inter-Token Latency (ITL media)  : 21.00ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 47.65 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1511
Chunks recibidos                 : 1510 (Razonamiento: 0 | Contenido: 1510)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 18.7506s
Tiempo total de ejecución       : 18.7507s
Inter-Token Latency (ITL media)  : 12.42ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 80.58 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 26.1877s
Tiempo total de ejecución       : 26.1878s
Inter-Token Latency (ITL media)  : 12.79ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 78.20 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1892
Chunks recibidos                 : 1891 (Razonamiento: 0 | Contenido: 1891)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 24.1669s
Tiempo total de ejecución       : 24.1671s
Inter-Token Latency (ITL media)  : 12.78ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 78.29 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1946
Chunks recibidos                 : 1945 (Razonamiento: 0 | Contenido: 1945)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 24.0866s
Tiempo total de ejecución       : 24.0867s
Inter-Token Latency (ITL media)  : 12.38ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 80.79 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1675
Chunks recibidos                 : 1674 (Razonamiento: 0 | Contenido: 1674)
Latencia al 1er Token (TTFT)     : 0.0002s
Tiempo neto de decodificación   : 16.7706s
Tiempo total de ejecución       : 16.7707s
Inter-Token Latency (ITL media)  : 10.02ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 99.88 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 18.2728s
Tiempo total de ejecución       : 18.2729s
Inter-Token Latency (ITL media)  : 8.93ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 112.08 tokens/s
======================================================================
```

Los resultados que muestra para Ollama revelan que la inferencia no colapsó, pero el servidor está priorizando la ejecución secuencial o se está viendo afectado por la falta de manejo de caché por lotes para concurrencia, lo cual es típico de su motor subyacente llama.cpp cuando no está específicamente configurado para manejar escenarios multiusuario.

Aquí está el análisis de los datos que has proporcionado:

- Variabilidad extrema de TPS: Vemos velocidades que van desde unos impresionantes 112.08 tokens/s hasta 46.80 tokens/s. Esta inestabilidad sugiere que Ollama no está procesando todas las peticiones al mismo tiempo de manera equitativa. Es probable que esté ejecutando algunas de manera aislada (alcanzando el pico máximo de tu hardware) y luego se sature intentando gestionar otras, provocando caídas de rendimiento a la mitad.
- TTFT aparentemente bajo: El tiempo al primer token (TTFT) se muestra como 0.0001s o 0.0002s en todas las peticiones. Sin embargo, en un entorno de alta concurrencia con Ollama sin PagedAttention, esto suele ser un artefacto del *prefill* inicial de una única petición que se registra, mientras que el resto sufre bloqueos no reflejados de manera precisa si el script espera secuencialmente.
- Inconsistencia en el número de tokens: A diferencia de SGLang o vLLM, donde la longitud de salida era consistente, aquí vemos peticiones que terminan en 1511 tokens, otras en 1892, e incluso algunas que se cortan en el límite estricto de 2048 tokens. Esto indica que bajo la presión de las peticiones múltiples, el modelo está perdiendo coherencia y cerrando las respuestas antes de tiempo, un síntoma de que el contexto de memoria se está degradando.
- Velocidades pico engañosas: Aunque 112 tokens/s es muy rápido, en un entorno de aula no te sirve de nada si un alumno obtiene esa velocidad mientras los demás esperan o reciben respuestas truncadas.

He realizado la prueba con 30 procesos en paralelo

```text
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1591
Chunks recibidos                 : 1590 (Razonamiento: 0 | Contenido: 1590)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 20.0110s
Tiempo total de ejecución       : 20.0111s
Inter-Token Latency (ITL media)  : 12.59ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 79.51 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1705
Chunks recibidos                 : 1704 (Razonamiento: 0 | Contenido: 1704)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 21.6504s
Tiempo total de ejecución       : 21.6505s
Inter-Token Latency (ITL media)  : 12.71ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 78.75 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1842
Chunks recibidos                 : 1841 (Razonamiento: 0 | Contenido: 1841)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 23.6110s
Tiempo total de ejecución       : 23.6112s
Inter-Token Latency (ITL media)  : 12.83ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 78.01 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1927
Chunks recibidos                 : 1926 (Razonamiento: 0 | Contenido: 1926)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 24.8558s
Tiempo total de ejecución       : 24.8559s
Inter-Token Latency (ITL media)  : 12.91ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 77.53 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1924
Chunks recibidos                 : 1923 (Razonamiento: 0 | Contenido: 1923)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 25.3847s
Tiempo total de ejecución       : 25.3848s
Inter-Token Latency (ITL media)  : 13.20ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 75.79 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 27.0796s
Tiempo total de ejecución       : 27.0797s
Inter-Token Latency (ITL media)  : 13.23ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 75.63 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1974
Chunks recibidos                 : 1973 (Razonamiento: 0 | Contenido: 1973)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 26.0798s
Tiempo total de ejecución       : 26.0799s
Inter-Token Latency (ITL media)  : 13.22ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 75.69 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 27.0001s
Tiempo total de ejecución       : 27.0002s
Inter-Token Latency (ITL media)  : 13.19ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 75.85 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1739
Chunks recibidos                 : 1738 (Razonamiento: 0 | Contenido: 1738)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 22.8495s
Tiempo total de ejecución       : 22.8496s
Inter-Token Latency (ITL media)  : 13.15ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 76.11 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1698
Chunks recibidos                 : 1697 (Razonamiento: 0 | Contenido: 1697)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 22.2412s
Tiempo total de ejecución       : 22.2414s
Inter-Token Latency (ITL media)  : 13.11ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 76.34 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1740
Chunks recibidos                 : 1739 (Razonamiento: 0 | Contenido: 1739)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 22.7763s
Tiempo total de ejecución       : 22.7763s
Inter-Token Latency (ITL media)  : 13.10ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 76.40 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1733
Chunks recibidos                 : 1732 (Razonamiento: 0 | Contenido: 1732)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 22.6788s
Tiempo total de ejecución       : 22.6789s
Inter-Token Latency (ITL media)  : 13.09ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 76.41 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1934
Chunks recibidos                 : 1933 (Razonamiento: 0 | Contenido: 1933)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 24.9251s
Tiempo total de ejecución       : 24.9252s
Inter-Token Latency (ITL media)  : 12.89ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 77.59 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1850
Chunks recibidos                 : 1849 (Razonamiento: 0 | Contenido: 1849)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 23.8623s
Tiempo total de ejecución       : 23.8624s
Inter-Token Latency (ITL media)  : 12.91ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 77.53 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1974
Chunks recibidos                 : 1973 (Razonamiento: 0 | Contenido: 1973)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 25.4253s
Tiempo total de ejecución       : 25.4254s
Inter-Token Latency (ITL media)  : 12.89ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 77.64 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.0002s
Tiempo neto de decodificación   : 26.3897s
Tiempo total de ejecución       : 26.3899s
Inter-Token Latency (ITL media)  : 12.89ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 77.61 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1718
Chunks recibidos                 : 1717 (Razonamiento: 0 | Contenido: 1717)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 22.4027s
Tiempo total de ejecución       : 22.4029s
Inter-Token Latency (ITL media)  : 13.05ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 76.69 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1539
Chunks recibidos                 : 1538 (Razonamiento: 0 | Contenido: 1538)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 19.8721s
Tiempo total de ejecución       : 19.8722s
Inter-Token Latency (ITL media)  : 12.92ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 77.45 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1784
Chunks recibidos                 : 1783 (Razonamiento: 0 | Contenido: 1783)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 23.2866s
Tiempo total de ejecución       : 23.2867s
Inter-Token Latency (ITL media)  : 13.06ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 76.61 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1908
Chunks recibidos                 : 1907 (Razonamiento: 0 | Contenido: 1907)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 24.6144s
Tiempo total de ejecución       : 24.6145s
Inter-Token Latency (ITL media)  : 12.91ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 77.52 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.0002s
Tiempo neto de decodificación   : 26.5947s
Tiempo total de ejecución       : 26.5949s
Inter-Token Latency (ITL media)  : 12.99ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 77.01 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 26.6824s
Tiempo total de ejecución       : 26.6825s
Inter-Token Latency (ITL media)  : 13.03ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 76.75 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 26.7008s
Tiempo total de ejecución       : 26.7009s
Inter-Token Latency (ITL media)  : 13.04ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 76.70 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1994
Chunks recibidos                 : 1993 (Razonamiento: 0 | Contenido: 1993)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 26.1085s
Tiempo total de ejecución       : 26.1086s
Inter-Token Latency (ITL media)  : 13.10ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 76.37 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1725
Chunks recibidos                 : 1724 (Razonamiento: 0 | Contenido: 1724)
Latencia al 1er Token (TTFT)     : 0.0002s
Tiempo neto de decodificación   : 22.4741s
Tiempo total de ejecución       : 22.4743s
Inter-Token Latency (ITL media)  : 13.04ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 76.75 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1781
Chunks recibidos                 : 1780 (Razonamiento: 0 | Contenido: 1780)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 23.0987s
Tiempo total de ejecución       : 23.0989s
Inter-Token Latency (ITL media)  : 12.98ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 77.10 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1835
Chunks recibidos                 : 1834 (Razonamiento: 0 | Contenido: 1834)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 24.0916s
Tiempo total de ejecución       : 24.0917s
Inter-Token Latency (ITL media)  : 13.14ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 76.17 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 30.4361s
Tiempo total de ejecución       : 30.4363s
Inter-Token Latency (ITL media)  : 14.87ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 67.29 tokens/s
======================================================================
^[[B----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1603
Chunks recibidos                 : 1602 (Razonamiento: 0 | Contenido: 1602)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 22.6049s
Tiempo total de ejecución       : 22.6050s
Inter-Token Latency (ITL media)  : 14.11ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 70.91 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1869
Chunks recibidos                 : 1868 (Razonamiento: 0 | Contenido: 1868)
Latencia al 1er Token (TTFT)     : 0.0001s
Tiempo neto de decodificación   : 23.2443s
Tiempo total de ejecución       : 23.2444s
Inter-Token Latency (ITL media)  : 12.44ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 80.41 tokens/s
======================================================================
```

Los resultados que muestra para Ollama bajo una carga de 30 peticiones simultáneas revelan un comportamiento inestable y poco equitativo. La ejecución muestra variaciones significativas, indicando que no todas las peticiones se procesan de manera simultánea ni eficiente.

Análisis de los resultados de Ollama

- Variabilidad en la velocidad de generación (TPS): Las métricas muestran velocidades que oscilan entre picos muy altos (por ejemplo, 80.41 tokens/s o 79.51 tokens/s) y caídas considerables (hasta 67.29 tokens/s). Esta fluctuación confirma que Ollama, apoyado en el motor `llama.cpp`, tiende a priorizar peticiones de forma secuencial en lugar de balancear la carga uniformemente como lo harían motores diseñados para alta concurrencia.
- Inconsistencia en la finalización de las respuestas: Se observa que la cantidad de tokens generados es altamente errática. Algunas peticiones se truncan en 1539 tokens o 1591 tokens, mientras que otras llegan al límite estricto impuesto por el script de 2048 tokens. Esta degradación del contexto demuestra que el servidor no puede mantener de manera fiable la coherencia de la memoria para 30 sesiones simultáneas.
- Latencia inicial engañosa: El tiempo reportado al primer token (TTFT) se mantiene en un valor fijo y extremadamente bajo (0.0001s o 0.0002s) en todos los casos. En escenarios de alta concurrencia con Ollama, esto a menudo es un artefacto de la forma en que el script registra el primer evento, sin reflejar los bloqueos reales y los tiempos de espera que experimentarían los alumnos que quedan encolados mientras otros procesos se ejecutan.
- Inter-Token Latency (ITL): Aunque la latencia media entre tokens parece buena (entre 12ms y 14ms), este dato está sesgado por las peticiones que se ejecutan más rápido de forma aislada, enmascarando la lentitud global del sistema al intentar procesar las 30 peticiones a lo largo del tiempo.

A diferencia de los entornos optimizados con *Continuous Batching* y *PagedAttention* o *RadixAttention* (como con vLLM o SGLang), Ollama en este escenario de estrés extremo no logra mantener una respuesta homogénea, lo que resultaría en respuestas incompletas o en tiempos de espera excesivos para muchos usuarios en el aula.

En resumen, estos resultados confirman el diagnóstico anterior: Ollama es excelente para una inferencia ultra-rápida de un solo usuario (alcanzando más de 100 TPS), pero carece del balanceo de carga estricto y la consistencia de memoria que vLLM o SGLang demuestran al repartir equitativamente los recursos de la VRAM entre 30 procesos.

### 5.3.2. Prueba de concurrencia con SGlang

```bash
seq 10 | xargs -n 1 -P 10 ./benchmark.sh http://localhost:30000/v1 Qwen/Qwen2.5-7B-Instruct-AWQ

----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1991
Chunks recibidos                 : 1990 (Razonamiento: 0 | Contenido: 1990)
Latencia al 1er Token (TTFT)     : 0.0003s
Tiempo neto de decodificación   : 87.7350s
Tiempo total de ejecución       : 87.7353s
Inter-Token Latency (ITL media)  : 44.09ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 22.69 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1991
Chunks recibidos                 : 1990 (Razonamiento: 0 | Contenido: 1990)
Latencia al 1er Token (TTFT)     : 0.0003s
Tiempo neto de decodificación   : 88.6621s
Tiempo total de ejecución       : 88.6625s
Inter-Token Latency (ITL media)  : 44.55ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 22.46 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1991
Chunks recibidos                 : 1990 (Razonamiento: 0 | Contenido: 1990)
Latencia al 1er Token (TTFT)     : 0.0003s
Tiempo neto de decodificación   : 87.7353s
Tiempo total de ejecución       : 87.7356s
Inter-Token Latency (ITL media)  : 44.09ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 22.69 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1991
Chunks recibidos                 : 1990 (Razonamiento: 0 | Contenido: 1990)
Latencia al 1er Token (TTFT)     : 0.0003s
Tiempo neto de decodificación   : 87.7348s
Tiempo total de ejecución       : 87.7351s
Inter-Token Latency (ITL media)  : 44.09ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 22.69 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1991
Chunks recibidos                 : 1990 (Razonamiento: 0 | Contenido: 1990)
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
Latencia al 1er Token (TTFT)     : 0.0003s
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tiempo neto de decodificación   : 87.7389s
Tokens generados (Salida)        : 1991
Tiempo total de ejecución       : 87.7393s
Chunks recibidos                 : 1990 (Razonamiento: 0 | Contenido: 1990)
Inter-Token Latency (ITL media)  : 44.09ms
Latencia al 1er Token (TTFT)     : 0.0003s
Tiempo neto de decodificación   : 87.7382s
----------------------------------------------------------------------
Tiempo total de ejecución       : 87.7384s
Inter-Token Latency (ITL media)  : 44.09ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 22.69 tokens/s
Velocidad de generación (TPS)   : 22.69 tokens/s
======================================================================
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens generados (Salida)        : 1991
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1991
Chunks recibidos                 : 1990 (Razonamiento: 0 | Contenido: 1990)
Latencia al 1er Token (TTFT)     : 0.0003s
Chunks recibidos                 : 1990 (Razonamiento: 0 | Contenido: 1990)
Tiempo neto de decodificación   : 87.7414s
Tiempo total de ejecución       : 87.7416s
Latencia al 1er Token (TTFT)     : 0.0003s
Inter-Token Latency (ITL media)  : 44.09ms
----------------------------------------------------------------------
Tiempo neto de decodificación   : 87.7373s
Velocidad de generación (TPS)   : 22.69 tokens/s
======================================================================
Tiempo total de ejecución       : 87.7376s
Inter-Token Latency (ITL media)  : 44.09ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 22.69 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1991
Chunks recibidos                 : 1990 (Razonamiento: 0 | Contenido: 1990)
Latencia al 1er Token (TTFT)     : 0.0003s
Tiempo neto de decodificación   : 87.7355s
Tiempo total de ejecución       : 87.7359s
Inter-Token Latency (ITL media)  : 44.09ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 22.69 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 1991
Chunks recibidos                 : 1990 (Razonamiento: 0 | Contenido: 1990)
Latencia al 1er Token (TTFT)     : 0.0003s
Tiempo neto de decodificación   : 87.7391s
Tiempo total de ejecución       : 87.7394s
Inter-Token Latency (ITL media)  : 44.09ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 22.69 tokens/s
======================================================================
```

La he realizado para una carga de 30 peticiones simultáneas y el resultado es idéntico:

Los resultados confirman que la arquitectura es lo suficientemente robusta como para soportar un aula completa de estudiantes interactuando con el servidor local de forma simultánea.

- Throughput Masivo (Rendimiento Global): Aunque la velocidad por proceso individual oscila entre 22.1 y 22.5 tokens/s, el servidor está procesando 30 peticiones a la vez. Esto significa que el motor de inferencia está generando un total combinado de más de 660 tokens por segundo, demostrando una eficiencia excepcional del *Continuous Batching*.
- RadixAttention en Acción (TTFT): El tiempo hasta el primer token sigue anclado en un asombroso ~0.0003s. Al enviar todos los procesos el mismo prompt de 379 tokens de entrada, SGLang procesa el *prefill* una sola vez y sirve el contexto de manera instantánea desde la caché para las 30 conexiones.
- Estabilidad del KV Cache en VRAM: Mantener 30 contextos activos, cada uno de ellos acumulando hasta ~2400 tokens totales (379 de entrada + ~2005 de salida), supone un estrés crítico para la memoria. La RTX 5070 Ti de 16 GB ha logrado alojar y gestionar todo este bloque de memoria dinámica sin sufrir ningún desbordamiento u error *Out of Memory* (OOM).
- Fluidez Ininterrumpida (ITL): El Inter-Token Latency apenas ha subido a ~45 milisegundos bajo esta carga extrema de 30 hilos concurrentes. Todos los usuarios conectados seguirían percibiendo el streaming de texto de forma completamente fluida en sus pantallas, manteniendo un margen enorme frente al límite crítico de degradación (100 ms).

Esta prueba de estrés valida que la combinación de SGLang con un modelo cuantizado en AWQ está perfectamente optimizada y lista para desplegarse en prácticas de laboratorio con alta concurrencia.

### 5.3.3. Prueba de concurrencia con vLLM

```text
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.0978s
Tiempo neto de decodificación   : 74.7478s
Tiempo total de ejecución       : 74.8456s
Inter-Token Latency (ITL media)  : 36.52ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 27.40 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.1340s
Tiempo neto de decodificación   : 74.7124s
Tiempo total de ejecución       : 74.8465s
Inter-Token Latency (ITL media)  : 36.50ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 27.41 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
                      RESULTADOS DE LA PRUEBA                         
Tokens generados (Salida)        : 2048
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Tokens generados (Salida)        : 2048
Latencia al 1er Token (TTFT)     : 0.1261s
Tiempo neto de decodificación   : 74.7124s
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Tiempo total de ejecución       : 74.8385s
Latencia al 1er Token (TTFT)     : 0.1418s
Inter-Token Latency (ITL media)  : 36.50ms
----------------------------------------------------------------------
----------------------------------------------------------------------
----------------------------------------------------------------------
Tiempo neto de decodificación   : 74.7124s
                      RESULTADOS DE LA PRUEBA                         
Tiempo total de ejecución       : 74.8542s
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 27.41 tokens/s
                      RESULTADOS DE LA PRUEBA                         
Inter-Token Latency (ITL media)  : 36.50ms
======================================================================
Tokens de entrada (Prompt)       : 379
----------------------------------------------------------------------
Tokens generados (Salida)        : 2048
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 27.41 tokens/s
======================================================================
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.1220s
Tokens de entrada (Prompt)       : 379
Tiempo neto de decodificación   : 74.7121s
Tiempo total de ejecución       : 74.8340s
Tokens generados (Salida)        : 2048
----------------------------------------------------------------------
Inter-Token Latency (ITL media)  : 36.50ms
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 27.41 tokens/s
======================================================================
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.1372s
Latencia al 1er Token (TTFT)     : 0.1232s
Tiempo neto de decodificación   : 74.7122s
Tiempo total de ejecución       : 74.8353s
Tiempo neto de decodificación   : 74.7126s
Inter-Token Latency (ITL media)  : 36.50ms
----------------------------------------------------------------------
Tiempo total de ejecución       : 74.8497s
Velocidad de generación (TPS)   : 27.41 tokens/s
======================================================================
Inter-Token Latency (ITL media)  : 36.50ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 27.41 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.1356s
Tiempo neto de decodificación   : 74.7124s
Tiempo total de ejecución       : 74.8480s
Inter-Token Latency (ITL media)  : 36.50ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 27.41 tokens/s
----------------------------------------------------------------------
======================================================================
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
----------------------------------------------------------------------
Tokens generados (Salida)        : 2048
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Tokens de entrada (Prompt)       : 379
Latencia al 1er Token (TTFT)     : 0.1321s
Tokens generados (Salida)        : 2048
Tiempo neto de decodificación   : 74.7126s
Tiempo total de ejecución       : 74.8447s
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Inter-Token Latency (ITL media)  : 36.50ms
Latencia al 1er Token (TTFT)     : 0.1285s
----------------------------------------------------------------------
Tiempo neto de decodificación   : 74.7124s
Velocidad de generación (TPS)   : 27.41 tokens/s
Tiempo total de ejecución       : 74.8410s
======================================================================
Inter-Token Latency (ITL media)  : 36.50ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 27.41 tokens/s
======================================================================
```

Los resultados de esta prueba con 30 procesos simultáneos confirman que vLLM escala de manera excepcional la RTX 5070 Ti de 16 GB, superando el rendimiento de decodificación bruta de SGLang bajo esta carga máxima.

- Throughput global (Rendimiento combinado): La velocidad de generación por hilo apenas se degrada frente a la prueba de 10 usuarios, manteniéndose en unos 26.35 tokens/s. Al mantener 30 peticiones concurrentes, tu hardware está escupiendo un asombroso rendimiento total de aproximadamente 790 tokens por segundo.
- Latencia del Prefill (TTFT): El tiempo para procesar el lote completo y devolver el primer token oscila entre 90ms y 162ms. Aunque no alcanza el inicio instantáneo (0.0003s) que logra SGLang al compartir el prefijo en memoria, 160ms sigue siendo una respuesta imperceptible que no penalizará la experiencia de los alumnos en el laboratorio.
- Estabilidad del Streaming (ITL): El Inter-Token Latency es extraordinariamente constante en ~37.9ms. El planificador de vLLM, usando PagedAttention, exprime el ancho de banda de la GPU de forma tan óptima que la fluidez del texto será perfecta y simultánea en las 30 terminales.
- Gestión de VRAM y límites: Mantener el *KV Cache* masivo de 30 contextos de más de 2000 tokens no ha provocado ningún desbordamiento OOM. Se observa además el comportamiento en las respuestas: unas concluyen la implementación del código de forma natural en 1994 tokens, mientras que otras agotan el tope estricto configurado por el parámetro max_tokens: 2048 de tu script.
### 5.3.4. Prueba de concurrencia con LMDeploy

```text
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 365
Tokens generados (Salida)        : 1992
Chunks recibidos                 : 1655 (Razonamiento: 0 | Contenido: 1655)
Latencia al 1er Token (TTFT)     : 2.5868s
Tiempo neto de decodificación   : 27.4119s
Tiempo total de ejecución       : 29.9987s
Inter-Token Latency (ITL media)  : 13.77ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 72.67 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 365
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 1708 (Razonamiento: 0 | Contenido: 1708)
Latencia al 1er Token (TTFT)     : 0.1879s
Tiempo neto de decodificación   : 30.8963s
Tiempo total de ejecución       : 31.0842s
Inter-Token Latency (ITL media)  : 15.09ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 66.29 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 365
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 1709 (Razonamiento: 0 | Contenido: 1709)
Latencia al 1er Token (TTFT)     : 2.7213s
Tiempo neto de decodificación   : 28.3021s
Tiempo total de ejecución       : 31.0234s
Inter-Token Latency (ITL media)  : 13.83ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 72.36 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 365
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 1708 (Razonamiento: 0 | Contenido: 1708)
Latencia al 1er Token (TTFT)     : 1.0128s
Tiempo neto de decodificación   : 30.0856s
Tiempo total de ejecución       : 31.0984s
Inter-Token Latency (ITL media)  : 14.70ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 68.07 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 365
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 1708 (Razonamiento: 0 | Contenido: 1708)
Latencia al 1er Token (TTFT)     : 0.9436s
Tiempo neto de decodificación   : 30.0784s
Tiempo total de ejecución       : 31.0220s
Inter-Token Latency (ITL media)  : 14.69ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 68.09 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 365
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 1709 (Razonamiento: 0 | Contenido: 1709)
Latencia al 1er Token (TTFT)     : 1.0015s
Tiempo neto de decodificación   : 30.0921s
Tiempo total de ejecución       : 31.0937s
Inter-Token Latency (ITL media)  : 14.70ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 68.06 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 365
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 1708 (Razonamiento: 0 | Contenido: 1708)
Latencia al 1er Token (TTFT)     : 1.0054s
Tiempo neto de decodificación   : 30.0896s
Tiempo total de ejecución       : 31.0950s
Inter-Token Latency (ITL media)  : 14.70ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 68.06 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 365
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 1709 (Razonamiento: 0 | Contenido: 1709)
Latencia al 1er Token (TTFT)     : 2.4752s
Tiempo neto de decodificación   : 28.5503s
Tiempo total de ejecución       : 31.0255s
Inter-Token Latency (ITL media)  : 13.95ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 71.73 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 365
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 1709 (Razonamiento: 0 | Contenido: 1709)
Latencia al 1er Token (TTFT)     : 0.9633s
Tiempo neto de decodificación   : 30.0887s
Tiempo total de ejecución       : 31.0520s
Inter-Token Latency (ITL media)  : 14.70ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 68.07 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 365
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 1708 (Razonamiento: 0 | Contenido: 1708)
Latencia al 1er Token (TTFT)     : 1.0246s
Tiempo neto de decodificación   : 30.0838s
Tiempo total de ejecución       : 31.1084s
Inter-Token Latency (ITL media)  : 14.70ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 68.08 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 365
----------------------------------------------------------------------
Tokens generados (Salida)        : 2048
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Chunks recibidos                 : 1711 (Razonamiento: 0 | Contenido: 1711)
Tokens de entrada (Prompt)       : 365
Latencia al 1er Token (TTFT)     : 2.5978s
Tokens generados (Salida)        : 2048
Tiempo neto de decodificación   : 28.3040s
Tiempo total de ejecución       : 30.9018s
Inter-Token Latency (ITL media)  : 13.83ms
Chunks recibidos                 : 1710 (Razonamiento: 0 | Contenido: 1710)
----------------------------------------------------------------------
Latencia al 1er Token (TTFT)     : 2.6066s
Tiempo neto de decodificación   : 28.3045s
Velocidad de generación (TPS)   : 72.36 tokens/s
Tiempo total de ejecución       : 30.9111s
======================================================================
Inter-Token Latency (ITL media)  : 13.83ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 72.36 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 365
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 1710 (Razonamiento: 0 | Contenido: 1710)
Latencia al 1er Token (TTFT)     : 2.6867s
Tiempo neto de decodificación   : 28.3278s
Tiempo total de ejecución       : 31.0144s
Inter-Token Latency (ITL media)  : 13.84ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 72.30 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 365
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 1710 (Razonamiento: 0 | Contenido: 1710)
Latencia al 1er Token (TTFT)     : 2.6769s
Tiempo neto de decodificación   : 28.3247s
Tiempo total de ejecución       : 31.0016s
Inter-Token Latency (ITL media)  : 13.84ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 72.30 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 365
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 1711 (Razonamiento: 0 | Contenido: 1711)
Latencia al 1er Token (TTFT)     : 2.6754s
Tiempo neto de decodificación   : 28.3251s
Tiempo total de ejecución       : 31.0005s
Inter-Token Latency (ITL media)  : 13.84ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 72.30 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 365
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 1711 (Razonamiento: 0 | Contenido: 1711)
Latencia al 1er Token (TTFT)     : 2.5728s
Tiempo neto de decodificación   : 28.3186s
Tiempo total de ejecución       : 30.8914s
Inter-Token Latency (ITL media)  : 13.83ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 72.32 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 365
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 1710 (Razonamiento: 0 | Contenido: 1710)
Latencia al 1er Token (TTFT)     : 2.5746s
Tiempo neto de decodificación   : 28.3223s
Tiempo total de ejecución       : 30.8969s
Inter-Token Latency (ITL media)  : 13.84ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 72.31 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 365
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 1710 (Razonamiento: 0 | Contenido: 1710)
Latencia al 1er Token (TTFT)     : 2.6102s
Tiempo neto de decodificación   : 28.3063s
Tiempo total de ejecución       : 30.9165s
Inter-Token Latency (ITL media)  : 13.83ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 72.35 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 365
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 1711 (Razonamiento: 0 | Contenido: 1711)
Latencia al 1er Token (TTFT)     : 2.6692s
Tiempo neto de decodificación   : 28.3389s
Tiempo total de ejecución       : 31.0081s
Inter-Token Latency (ITL media)  : 13.84ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 72.27 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 365
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 1710 (Razonamiento: 0 | Contenido: 1710)
Latencia al 1er Token (TTFT)     : 2.6522s
Tiempo neto de decodificación   : 28.3197s
Tiempo total de ejecución       : 30.9719s
Inter-Token Latency (ITL media)  : 13.83ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 72.32 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 365
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 1710 (Razonamiento: 0 | Contenido: 1710)
Latencia al 1er Token (TTFT)     : 2.6179s
Tiempo neto de decodificación   : 28.3136s
Tiempo total de ejecución       : 30.9315s
Inter-Token Latency (ITL media)  : 13.83ms
----------------------------------------------------------------------
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 72.33 tokens/s
                      RESULTADOS DE LA PRUEBA                         
======================================================================
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 365
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 1710 (Razonamiento: 0 | Contenido: 1710)
Latencia al 1er Token (TTFT)     : 2.6380s
Tiempo neto de decodificación   : 28.3268s
Tiempo total de ejecución       : 30.9648s
Inter-Token Latency (ITL media)  : 13.84ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 72.30 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 365
Tokens generados (Salida)        : 2048
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
Chunks recibidos                 : 1711 (Razonamiento: 0 | Contenido: 1711)
----------------------------------------------------------------------
Latencia al 1er Token (TTFT)     : 2.6311s
Tokens de entrada (Prompt)       : 365
Tiempo neto de decodificación   : 28.3226s
Tokens generados (Salida)        : 2048
Tiempo total de ejecución       : 30.9538s
Inter-Token Latency (ITL media)  : 13.84ms
Chunks recibidos                 : 1710 (Razonamiento: 0 | Contenido: 1710)
----------------------------------------------------------------------
Latencia al 1er Token (TTFT)     : 2.6556s
Velocidad de generación (TPS)   : 72.31 tokens/s
Tiempo neto de decodificación   : 28.3244s
======================================================================
----------------------------------------------------------------------
Tiempo total de ejecución       : 30.9800s
Inter-Token Latency (ITL media)  : 13.84ms
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 72.31 tokens/s
Tokens de entrada (Prompt)       : 365
======================================================================
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 1710 (Razonamiento: 0 | Contenido: 1710)
Latencia al 1er Token (TTFT)     : 2.6128s
Tiempo neto de decodificación   : 28.3287s
Tiempo total de ejecución       : 30.9415s
Inter-Token Latency (ITL media)  : 13.84ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 72.29 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 365
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 1711 (Razonamiento: 0 | Contenido: 1711)
----------------------------------------------------------------------
Latencia al 1er Token (TTFT)     : 2.6242s
                      RESULTADOS DE LA PRUEBA                         
Tiempo neto de decodificación   : 28.3176s
----------------------------------------------------------------------
Tiempo total de ejecución       : 30.9419s
Inter-Token Latency (ITL media)  : 13.83ms
Tokens de entrada (Prompt)       : 365
----------------------------------------------------------------------
Tokens generados (Salida)        : 2048
Velocidad de generación (TPS)   : 72.32 tokens/s
======================================================================
Chunks recibidos                 : 1710 (Razonamiento: 0 | Contenido: 1710)
Latencia al 1er Token (TTFT)     : 2.5747s
Tiempo neto de decodificación   : 28.3183s
Tiempo total de ejecución       : 30.8929s
Inter-Token Latency (ITL media)  : 13.83ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 72.32 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 365
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 1710 (Razonamiento: 0 | Contenido: 1710)
Latencia al 1er Token (TTFT)     : 2.6274s
Tiempo neto de decodificación   : 28.3347s
Tiempo total de ejecución       : 30.9621s
Inter-Token Latency (ITL media)  : 13.84ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 72.28 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 365
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 1710 (Razonamiento: 0 | Contenido: 1710)
Latencia al 1er Token (TTFT)     : 2.6961s
Tiempo neto de decodificación   : 28.3303s
Tiempo total de ejecución       : 31.0264s
Inter-Token Latency (ITL media)  : 13.84ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 72.29 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 365
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 1710 (Razonamiento: 0 | Contenido: 1710)
Latencia al 1er Token (TTFT)     : 2.6500s
Tiempo neto de decodificación   : 28.3287s
Tiempo total de ejecución       : 30.9788s
Inter-Token Latency (ITL media)  : 13.84ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 72.29 tokens/s
======================================================================
```

Los resultados obtenidos con LMDeploy sobre el modelo Qwen/Qwen2.5-7B-Instruct-AWQ en la RTX 5070 Ti (16 GB) demuestran una capacidad de decodificación sobresaliente que supera en rendimiento bruto al resto de motores evaluados bajo carga concurrente.

Conclusiones de las pruebas con LMDeploy

A. Prueba Unitaria (1 petición individual)

- Rendimiento de generación (TPS): Alcanza 95.19 tokens/s, completando los 2048 tokens de salida en un tiempo total de 21.62 segundos (21.51 s netos de decodificación). Se sitúa como el motor más rápido sobre pesos AWQ en prueba individual, triplicando el rendimiento registrado en los tests unitarios de vLLM (28.59 TPS) y SGLang (25.94 TPS), y solo por debajo de Ollama (128.44 TPS).
- Latencia inicial (TTFT): Registra 0.1114 s (~111 ms) para procesar los 365 tokens de entrada, ofreciendo una respuesta inicial prácticamente instantánea.
- Fluidez de lectura (ITL): Mantiene una latencia entre tokens de 10.51 ms, garantizando un streaming en pantalla inmediato y sin tirones.

B. Prueba de Estrés y Concurrencia (30 peticiones simultáneas)

- Velocidad sostenida por usuario: A diferencia de vLLM y SGLang (que bajan al rango de 22–27 TPS por hilo), LMDeploy mantiene una velocidad de entre 66.29 y 72.67 tokens/s en cada una de las 30 terminales simultáneas.
- Throughput global masivo: Al sostener una media de ~71 TPS por usuario en 30 procesos paralelos, el servidor alcanza un rendimiento combinado superior a los 2.100 tokens por segundo, casi triplicando la tasa global de vLLM (~790 TPS) y SGLang (~660 TPS).
- Tiempo de resolución en el aula: Las 30 peticiones finalizan de forma sincronizada en ~31 segundos (frente a los ~74.8 s de vLLM y ~87.7 s de SGLang). Además, mantiene una consistencia total en la generación: 29 de las 30 peticiones alcanzan el tope estricto de 2048 tokens y una concluye de forma natural en 1992 tokens, sin sufrir los truncamientos prematuros ni la pérdida de coherencia observada en Ollama.
- Penalización en el arranque (TTFT por lotes): El único compromiso para lograr esta velocidad de decodificación está en la cola de *prefill*. La latencia al primer token se escalona en tres grupos: un primer bloque arranca en 0.18 s, un segundo grupo en ~0.94s – 1.02 s, y el grueso de las peticiones espera entre 2.47 s y 2.72 s antes de recibir el primer token. Una vez superados esos 2.6 segundos iniciales, la generación vuela con un ITL de 13.77 a 15.09 ms.
- Agrupación de paquetes de red (Chunking): Se observa que para 2048 tokens generados se reciben ~1708–1711 *chunks* SSE, lo que indica que LMDeploy agrupa ocasionalmente más de un token por paquete de red para optimizar el tráfico HTTP bajo alta carga.
### 5.3.5. Prueba de concurrencia con TensorLLM

```text
======================================================================
                  BENCHMARK DE RENDIMIENTO LLM                       
======================================================================
Endpoint : http://localhost:8000/v1
Modelo   : Qwen/Qwen2.5-7B-Instruct
Max Tok  : 2048
Modo     : Streaming (SSE)
======================================================================
Iniciando stream y registrando telemetría...
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.0239s
Tiempo neto de decodificación   : 29.2091s
Tiempo total de ejecución       : 29.2330s
Inter-Token Latency (ITL media)  : 14.27ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 70.12 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.0288s
Tiempo neto de decodificación   : 29.2143s
Tiempo total de ejecución       : 29.2432s
Inter-Token Latency (ITL media)  : 14.27ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 70.10 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.0308s
Tiempo neto de decodificación   : 29.2252s
Tiempo total de ejecución       : 29.2561s
Inter-Token Latency (ITL media)  : 14.28ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 70.08 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.0141s
Tiempo neto de decodificación   : 29.2386s
Tiempo total de ejecución       : 29.2527s
Inter-Token Latency (ITL media)  : 14.28ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 70.04 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.0328s
Tiempo neto de decodificación   : 29.2492s
Tiempo total de ejecución       : 29.2821s
Inter-Token Latency (ITL media)  : 14.29ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 70.02 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.0371s
Tiempo neto de decodificación   : 29.2537s
Tiempo total de ejecución       : 29.2908s
Inter-Token Latency (ITL media)  : 14.29ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 70.01 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.0277s
Tiempo neto de decodificación   : 29.2579s
Tiempo total de ejecución       : 29.2856s
Inter-Token Latency (ITL media)  : 14.29ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 70.00 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.0128s
Tiempo neto de decodificación   : 29.2551s
Tiempo total de ejecución       : 29.2679s
Inter-Token Latency (ITL media)  : 14.29ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 70.00 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.0356s
Tiempo neto de decodificación   : 29.2629s
Tiempo total de ejecución       : 29.2985s
Inter-Token Latency (ITL media)  : 14.30ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 69.99 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.0262s
Tiempo neto de decodificación   : 29.2650s
Tiempo total de ejecución       : 29.2911s
Inter-Token Latency (ITL media)  : 14.30ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 69.98 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.0313s
Tiempo neto de decodificación   : 29.2640s
Tiempo total de ejecución       : 29.2953s
Inter-Token Latency (ITL media)  : 14.30ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 69.98 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.0359s
Tiempo neto de decodificación   : 29.2680s
Tiempo total de ejecución       : 29.3039s
Inter-Token Latency (ITL media)  : 14.30ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 69.97 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.0292s
Tiempo neto de decodificación   : 29.2671s
Tiempo total de ejecución       : 29.2963s
Inter-Token Latency (ITL media)  : 14.30ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 69.98 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.0428s
Tiempo neto de decodificación   : 29.2683s
Tiempo total de ejecución       : 29.3111s
Inter-Token Latency (ITL media)  : 14.30ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 69.97 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.2345s
Tiempo neto de decodificación   : 29.0459s
Tiempo total de ejecución       : 29.2804s
Inter-Token Latency (ITL media)  : 14.19ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 70.51 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.2174s
Tiempo neto de decodificación   : 29.0342s
----------------------------------------------------------------------
Tiempo total de ejecución       : 29.2516s
Inter-Token Latency (ITL media)  : 14.18ms
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 70.54 tokens/s
======================================================================
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.2165s
Tiempo neto de decodificación   : 29.0324s
Tiempo total de ejecución       : 29.2489s
Inter-Token Latency (ITL media)  : 14.18ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 70.54 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.2713s
Tiempo neto de decodificación   : 29.0289s
Tiempo total de ejecución       : 29.3001s
Inter-Token Latency (ITL media)  : 14.18ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 70.55 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.2119s
Tiempo neto de decodificación   : 29.0302s
Tiempo total de ejecución       : 29.2420s
Inter-Token Latency (ITL media)  : 14.18ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 70.55 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.1862s
Tiempo neto de decodificación   : 29.0328s
Tiempo total de ejecución       : 29.2189s
Inter-Token Latency (ITL media)  : 14.18ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 70.54 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.2056s
Tiempo neto de decodificación   : 29.0305s
Tiempo total de ejecución       : 29.2361s
Inter-Token Latency (ITL media)  : 14.18ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 70.55 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.2689s
Tiempo neto de decodificación   : 29.0325s
Tiempo total de ejecución       : 29.3014s
Inter-Token Latency (ITL media)  : 14.18ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 70.54 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.2612s
Tiempo neto de decodificación   : 29.0329s
Tiempo total de ejecución       : 29.2941s
Inter-Token Latency (ITL media)  : 14.18ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 70.54 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.2229s
Tiempo neto de decodificación   : 29.0338s
Tiempo total de ejecución       : 29.2567s
Inter-Token Latency (ITL media)  : 14.18ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 70.54 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.1835s
Tiempo neto de decodificación   : 29.0326s
Tiempo total de ejecución       : 29.2161s
Inter-Token Latency (ITL media)  : 14.18ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 70.54 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.2174s
Tiempo neto de decodificación   : 29.0337s
Tiempo total de ejecución       : 29.2511s
Inter-Token Latency (ITL media)  : 14.18ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 70.54 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.2027s
Latencia al 1er Token (TTFT)     : 0.2230s
Tiempo neto de decodificación   : 29.0344s
Tiempo neto de decodificación   : 29.0296s
Tiempo total de ejecución       : 29.2371s
Tiempo total de ejecución       : 29.2526s
Inter-Token Latency (ITL media)  : 14.18ms
Inter-Token Latency (ITL media)  : 14.18ms
----------------------------------------------------------------------
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 70.55 tokens/s
Velocidad de generación (TPS)   : 70.54 tokens/s
======================================================================
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.2493s
Tiempo neto de decodificación   : 29.0358s
Tiempo total de ejecución       : 29.2851s
Inter-Token Latency (ITL media)  : 14.18ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 70.53 tokens/s
======================================================================
----------------------------------------------------------------------
                      RESULTADOS DE LA PRUEBA                         
----------------------------------------------------------------------
Tokens de entrada (Prompt)       : 379
Tokens generados (Salida)        : 2048
Chunks recibidos                 : 2048 (Razonamiento: 0 | Contenido: 2048)
Latencia al 1er Token (TTFT)     : 0.1843s
Tiempo neto de decodificación   : 29.0344s
Tiempo total de ejecución       : 29.2187s
Inter-Token Latency (ITL media)  : 14.18ms
----------------------------------------------------------------------
Velocidad de generación (TPS)   : 70.54 tokens/s
======================================================================
```

### Análisis detallado de las métricas:

- Latencia al 1er Token (TTFT: 0.0239 s / ~24 ms): Es un tiempo de respuesta inicial extraordinariamente rápido. Al procesar los 379 tokens de entrada en apenas 24 milisegundos, el usuario percibe que el modelo empieza a escribir prácticamente de inmediato.
- Velocidad de generación (TPS: 70.12 tokens/s): Una tasa de más de 70 tokens por segundo garantiza que la redacción del texto en la pantalla vuele. Es un rendimiento sobresaliente para un modelo de 7B parámetros, aprovechando al máximo el ancho de banda de la GPU.
- Inter-Token Latency (ITL media: 14.27 ms): El tiempo entre token y token se mantiene muy por debajo del umbral crítico de los 50 ms, lo que asegura que el flujo de streaming sea completamente continuo, fluido y sin saltos visuales.
- Tokens de salida (2048 exactos): La generación alcanzó el límite máximo (`max_tokens: 2048`) configurado en el script, completando una respuesta densa y extensa (equivalente a unas 1.500 palabras técnicas) en poco más de 29 segundos totales de ejecución neta, sin sufrir cortes prematuros ni degradación de memoria.

Este tipo de ejecuciones confirman que el motor configurado con `--tool-call-parser qwen` y la optimización AWQ mantiene una eficiencia sobresaliente y un comportamiento totalmente predecible para el entorno de trabajo.

### 6. Conclusiones

Los motores evaluados (vLLM, SGLang, LMDeploy y TensorLLM) soportan adecuadamente las prácticas de despliegue local. LMDeploy y TensorLLM destacan por un throughput masivo en concurrencia masiva (superando los 2.000 TPS globales), vLLM ofrece un excelente equilibrio con una baja latencia entre tokens, y SGLang conserva la ventaja de RadixAttention para arranques inmediatos al compartir contextos o prompts de sistema idénticos.

vLLM y SGLang son más rápidos ya que gestionan las peticiones de forma paralela, no secuencial como Ollama.

vLLM es un motor más rápido para peticiones concurrentes pero tiene el inconveniente que hay que reservar la memoria VRAM inicialmente (modelo, espacio para peticiones). Los modelos que se pueden utilizar están más limitados por la reserva de espacio. Con SGLang la gestión de la VRAM es más dinámica, mejorando cuando se comparten contextos (mismas prácticas por parte de los alumnos/as, mismo system prompt,...)

Se han realizado para finalizar pruebas con LMDeploy

Tabla Resumen de Rendimiento

| Métrica / Escenario | Ollama (qwen2.5:7b) | SGLang (Qwen2.5-7B-AWQ) | vLLM (Qwen2.5-7B-AWQ) | LMDeploy (Qwen2.5-7B-AWQ) | TensorLLM (Qwen2.5-7B) |
| --- | --- | --- | --- | --- | --- |
| 1 Usuario: Velocidad (TPS) | 128.44 tok/s | 25.94 tok/s | 28.59 tok/s *(110.88 en test previo)* | 95.19 tok/s | 87.23 tok/s |
| 1 Usuario: TTFT | 0.0002 s | 0.0003 s | 149.84 s *(carga en frío)* / 0.055 s | 0.1114 s | 0.3241 s |
| 1 Usuario: ITL media | 7.79 ms | 38.58 ms | 35.00 ms *(9.02 ms en test previo)* | 10.51 ms | 11.47 ms |
| 1 Usuario: Tiempo total | 15.94 s | 75.07 s | 221.48 s *(con carga)* / 18.52 s | 21.62 s | 23.80 s |
| 30 Usuarios: TPS por hilo | 67.29 – 80.41 tok/s *(secuencial)* | 22.10 – 22.69 tok/s | 26.35 – 27.41 tok/s | 66.29 – 72.67 tok/s | 69.97 – 70.55 tok/s |
| 30 Usuarios: Throughput Global | N/A *(encolado secuencial)* | ~660 tok/s | ~790 tok/s | ~2.130 tok/s | ~2.115 tok/s |
| 30 Usuarios: TTFT | 0.0001 s *(artefacto de cola)* | 0.0003 s *(RadixAttention)* | 0.097 – 0.162 s | 0.18 s a 2.72 s | 0.012 s a 0.271 s |
| 30 Usuarios: ITL media | 12.44 – 14.87 ms *(sesgado)* | ~44.09 – 45.00 ms | ~36.50 – 37.90 ms | 13.77 – 15.09 ms | 14.18 – 14.30 ms |
| 30 Usuarios: Tiempo por lote | Variable / Encolado | ~87.73 s | ~74.84 s | ~30.95 s | ~29.25 s |
| Estabilidad de Salida (30 usu.) | Errática (trunca entre 1539–2048) | Alta (1991 tokens homogéneos) | Perfecta (1994–2048 tokens) | Perfecta (1992–2048 tokens) | Perfecta (2048 tokens homogéneos) |

Análisis Comparativo por Motor para Entorno de Aula

- LMDeploy (Máxima potencia en concurrencia y cuantización AWQ): Es el claro ganador en velocidad de generación multiusuario. Sus kernels optimizados para modelos cuantizados en 4 bits (AWQ) permiten que 30 alumnos reciban respuestas complejas de 2048 tokens en apenas 31 segundos a más de 70 tokens/s cada uno, sin agotar los 16 GB de VRAM. Su única desventaja frente a vLLM o SGLang es que las últimas peticiones del lote tardan ~2.6 segundos en empezar a escribir, un peaje mínimo si a cambio terminan de redactar 44 segundos antes que en vLLM.
- vLLM (Equilibrio y baja latencia inicial): Destaca por su planificador con *PagedAttention*, logrando un balanceo milimétrico donde los 30 usuarios arrancan en apenas ~130 ms y avanzan exactamente al mismo ritmo (~27.4 TPS y 36.5 ms de ITL). Sin embargo, exige reservar la memoria VRAM de antemano (limitando el tamaño de los modelos) y su velocidad de decodificación con pesos AWQ bajo carga es casi tres veces inferior a la de LMDeploy.
- SGLang (Especialista en contextos compartidos): Su tecnología *RadixAttention* brilla cuando todos los alumnos envían exactamente el mismo *system prompt* o enunciado de práctica, clavando el tiempo al primer token en 0.0003 segundos para las 30 conexiones simultáneas y ofreciendo una gestión de VRAM muy dinámica. En velocidad bruta de generación queda ligeramente por detrás de vLLM (~22.6 TPS por alumno, ~87.7 s en total), pero garantiza fluidez total (~44 ms de ITL).
- Ollama (Ideal para uso individual, descartado para concurrencia en aula): Ofrece la mayor velocidad punta para un único usuario (128.44 TPS) y la gestión más cómoda de modelos sin reserva fija de VRAM. No obstante, al carecer de un balanceo real para alta concurrencia, procesa las peticiones de forma secuencial o desigual bajo estrés de 10 y 30 usuarios, provocando que el contexto se degrade y las respuestas se corten prematuramente (entre 1511 y 1850 tokens).
- TensorLLM (Excelente rendimiento global y latencias muy reducidas): Demuestra un comportamiento de alto rendimiento muy similar al de LMDeploy en concurrencia masiva, alcanzando unos 70.5 tokens/s por hilo y un throughput global superior a los 2.110 tokens/s. Además, destaca por reducir significativamente la latencia inicial al primer token (TTFT entre 12 ms y 270 ms) en comparación con LMDeploy, completando el lote de 30 usuarios en solo ~29.25 segundos con perfecta estabilidad en la generación.
