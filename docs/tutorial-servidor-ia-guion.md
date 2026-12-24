# Guión del vídeo tutorial: Servidor de IA Local

Este documento acompaña al vídeo generado [`tutorial-servidor-ia.mp4`](./tutorial-servidor-ia.mp4) (`1280×720`, `12 fps`, `05:44 min`, voz neuronal `es-ES-AlvaroNeural`). Incluye los **marcas de tiempo actualizados**, la **locución** y los **comandos exactos** listos para copiar y pegar.

---

## Índice de capítulos y locución

| Marca de tiempo | Capítulo | Locución sugerida / Subtítulos |
| :---: | :--- | :--- |
| `00:00` | **Introducción** | Bienvenido al tutorial de nuestro servidor de IA local. Nuestro servidor cuenta con dos Intel Xeon, 470 GiB RAM y una tarjeta RTX 5070 Ti de 16 GB. Este servidor cuenta con una unidad de disco de 1TB. Si estás empezando con la IA local es interesante leer el documento de introducción a la IA local.|
| `00:24` | **Paso 1 · Conexión SSH** | Estando en la red del departamento o mediante conexión VPN nos podemos conectar al servidor mediante ssh y usuario@172.16.0.20. Nos pedirá la contraseña establecida para nuestros servidores. Al conectarnos, entramos en la carpeta personal de `usuario`. Si hacemos `ls` veremos una serie de carpetas. En la carpeta Docker existen varias carpetas con las distintas configuraciones que se han probado. En la carpeta Docs están los documentos que se han generado hasta ahora. En la carpeta benchmark está todo lo relativo a las pruebas realizadas. El último despliegue que está operativo  está en la carpeta `SGlang-llama`. Podemos comprobar el estado de la GPU y de los contendores activos actualmente  con `nvidia-smi && docker ps`. |
| `01:17` | **Estado real del servidor** | Si revisamos la salida real de `nvidia-smi` veremos que actualmente se están utilizando ~15,2 GiB de los  16,3 GiB , es decir, solo tenemos 665 MiB libres) y con la orden `docker ps` podemos ver los 8 contenedores activos. En las primeras pruebas solo se levantaban dos contenedores, openweb ui y el motor a probar. Ahora mismo son 8 contenedores. En el documento despliegue-stack-ia-produccion podrás saber más sobre que se ha montado y para que.|
| `01:51` | **Paso 2 · Organización de carpetas** | En `SGlang-llama` están todos los ficheros de configuración (`docker-compose.yml`, `.env`, `litellm_config.yaml`, `init-db.sh`, `searxng/settings.yml`). En la ruta `/srv/ai-models` se alojan los modelos montados en solo lectura (`:ro`). Se han descargado varios modelos para hacer pruebas. Es interesante ver el documento sobre las pruebas de modelos de IA local. En `docker/` están el resto de motores que se ha probado (`Ollama`, `vLLM`, `sglang`, `llama-cpp`, `LMDeploy`, `tensorRT`). En el documento sobre las pruebas de motores puedes ver como se han realizado y los resultados obtenidos |
| `02:37` | **Paso 3 · Parar un despliegue** | Regla de oro: solo puede haber un único motor activo en GPU para evitar errores `CUDA Out of Memory`. Podemos parar todo el stack (`docker compose down`) o solo el contenedor SGLang (`docker stop sglang-gemma4-12b && docker rm sglang-gemma4-12b`), verificando después con `nvidia-smi`. |
| `02:57` | **Paso 4 · Levantar otro despliegue** | Podemos activar el perfil bajo demanda 26B con (`docker compose --profile 26b up -d --no-deps sglang-chat-26b`). Este perfil ese más para pruebas puntuales, ya que es algo más lento ya que el modelo no entra entero en VRAM y por tanto es más lento. En el perfil diario 12B la velocidad es mucho superior (`docker compose up -d --no-deps sglang-chat`), o levantar otro motor, por ejemplo  `vLLM`. Cuando levantamos un despliegue tarda unos minutos, mientras se carga el modelo en VRAM. Seguimos los logs hasta ver `The server is fired up and ready to roll!`. |
| `03:31` | **Paso 5 · Acceso a Open WebUI** | En el navegador podemos acceder a OpenWeb UI indicando la ip y el puerto `172.16.0.20:3000`. Repasamos el selector de modelo (`gemma-4-chat`), la caja de chat, podemos adjuntar capturas, archivos (`+`), podemos hacer que use búsqueda web cuando no tiene un conocimiento o es algo muy actual, barra lateral (Nuevo Chat, Buscar, Espacio de Trabajo) y menú de usuario. |
| `04:01` | **Paso 6 · Administración y usuarios** | En **Panel de Administración > Usuarios** creamos cuentas individuales o importamos en lote con CSV UTF-8 separado por comas (`Name,Email,Password,Role`). |
| `04:16` | **Paso 7 · Búsqueda web (SearXNG)** | Se ha instalado un contenedor para que se puedan hacer búsquedas en internet cuando queremos respuestas actualizadas o sobre algo que no sabe nuestro modelo. En **Ajustes > Búsqueda Web** confirmamos `searxng`, URL interna `http://searxng:8080/search?q=<query>`, `5` resultados y `10` peticiones concurrentes. |
| `04:40` | **Paso 8 · Conocimiento / RAG** | Openweb UI permite crear una base de conocimiento En **Espacio de Trabajo > Conocimiento** subimos PDFs para consultas RAG aceleradas en GPU con `llama-embed` (`BAAI/bge-m3`) y `Qdrant`. Esto permite subir manuales, documentación, legislación específica para que se aplique junto a nuestro modelo|
| `05:03` | **Extra · Parámetros del modelo** | OpenWebUI permite en **Ajustes > Modelos** ajustar el **Prompt del sistema**, es decir, como queremos que se comporte nuestro modelo. Por ejemplo que no de soluciones directamente y explique como solucionar un problema, que sea estricto con la normativa. También se pueden modificar distintos parámetros para ajustar nuestro modelo, por ejemplo la **Temperatura** y `max_tokens` (ignorando los parámetros etiquetados con `(Ollama)`). |
| `05:29` | **Resumen y cierre** | Hoja de referencia rápida con los comandos SSH y URLs principales (`:3000` Open WebUI, `:4000/ui` LiteLLM). |

---

## Comandos rápidos

```bash
# 1. Conectar por SSH
ssh usuario@172.16.0.20

# 2. Comprobar GPU y contenedores
nvidia-smi
docker ps

# 3. Ver carpetas clave
ls -la ~/SGlang-llama
ls -lh /srv/ai-models

# 4. Parar todo el stack actual
cd ~/SGlang-llama && docker compose down

# 5. Alternar de Gemma 4 12B (diario) a 26B (bajo demanda) sin reiniciar el resto
docker stop sglang-gemma4-12b && docker rm sglang-gemma4-12b
docker compose --profile 26b up -d --no-deps sglang-chat-26b

# 6. Volver a Gemma 4 12B
docker stop sglang-gemma4-26b && docker rm sglang-gemma4-26b
docker compose up -d --no-deps sglang-chat

# 7. Ver logs de arranque
docker compose logs -f sglang-chat
```

## Accesos web

- **Open WebUI (Chat, RAG y Admin):** `http://172.16.0.20:3000`
- **LiteLLM Proxy (UI de claves):** `http://172.16.0.20:4000/ui`
- **API OpenAI (VS Code Continue):** `http://172.16.0.20:4000/v1`
- **SearXNG (diagnóstico local en el servidor):** `http://127.0.0.1:8080`
