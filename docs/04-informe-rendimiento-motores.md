![Imagen 1](img/04-informe-rendimiento-motores-img1.png)

INFORME TÉCNICO • NOVIEMBRE 2026 • C.E.L.I.A.

# Rendimiento comparativo de motores de inferencia LLM

*Evaluación de Ollama, vLLM, SGLang, LMDeploy y TRT-LLM en entorno de alta concurrencia*

EQUIPO DE PRUEBA: xxxxxxx. Modelos evaluados: Qwen2.5:7b y Qwen2.5-7B-Instruct-AWQ.

## Resumen ejecutivo

- Ollama: Destaca como el motor más rápido para un único usuario con 128.44 tokens/s, impulsado por llama.cpp, pero su arquitectura secuencial degrada el rendimiento bajo alta concurrencia en laboratorios.
- vLLM y SGLang: Ofrecen excelente estabilidad multiusuario mediante PagedAttention y RadixAttention (~790 TPS y ~660 TPS globales respectivamente para 30 sesiones). SGLang brilla con un TTFT casi instantáneo (~0.0003s) ante prompts compartidos.
- LMDeploy: se posiciona como el claro dominador en rendimiento bruto de decodificación y throughput global multiusuario sobre pesos AWQ, alcanzando más de 2.130 tokens/s combinados y completando lotes de 30 alumnos en solo ~31 segundos.
- TensorRT-LLM:.
## Conexión al servidor y despliegue

El entorno de pruebas se configuró sobre un servidor dedicado mediante acceso SSH (`ssh usuario@172.16.0.20`), estructurando los volúmenes en `/srv/ai-models/{ollama,hf_cache,gguf}` con permisos abiertos (777) para experimentación ágil con Docker Compose. Se aislaron entornos independientes para Ollama, vLLM, SGLang, LMDeploy y TRT-LLM con el fin de auditar la eficiencia temporal, el consumo de VRAM y el comportamiento ante peticiones simultáneas.

NOTA: LMDeploy no se pudo desplegar con contenedores, por lo que se realizó la instalación, se puede iniciar y parar como un servicio

## Pruebas unitarias (1 Usuario)

Las pruebas unitarias individuales miden la velocidad máxima de generación (TPS), latencia al primer token (TTFT) y la latencia entre tokens (ITL) utilizando modelos optimizados (Qwen2.5:7b para Ollama y Qwen2.5-7B-Instruct-AWQ para el resto de motores).

| Motor / Configuración | Velocidad (TPS) | Latencia TTFT | ITL Media | Tiempo Total (2048 tok) |
| --- | --- | --- | --- | --- |
| Ollama (qwen2.5:7b) | 128.44 tok/s | 0.0002 s | 7.79 ms | 15.94 s |
| LMDeploy (AWQ) | 95.19 tok/s | 0.1114 s | 10.51 ms | 21.62 s |
| vLLM (AWQ) | 28.59 tok/s | 0.0550 s | 35.00 ms | 18.52 s (110 tok/s pr.) |
| SGLang (AWQ) | 25.94 tok/s | 0.0003 s | 38.55 ms | 78.98 s |
| TRT-LLM (AWQ) | 87.23 tok/s | 0.3241 s | 11.47 ms | 23.80 s |

## Pruebas de concurrencia (30 peticiones simultáneas)

Simulando un escenario de aula con 30 usuarios concurrentes enviando peticiones pesadas (prompt de ~370 tokens y salida de hasta 2048 tokens):

- LMDeploy: Lidera la concurrencia con 66.29 – 72.67 TPS por hilo y un throughput global de ~2.130 tokens/s, resolviendo todo el lote en ~31 segundos de manera homogénea.
- vLLM: Mantiene una estabilidad excelente con 26.35 – 27.41 TPS por hilo (~790 TPS globales) y un TTFT inferior a 160 ms gracias a PagedAttention.
- SGLang: Destaca por su RadixAttention, manteniendo un TTFT invariable de 0.0003 s al compartir el prompt base, con un rendimiento global de ~660 TPS.
- TRT-LLM: Aunque el rendimiento es muy alto, no se aprecian grandes diferencias con LMDeploy en las pruebas de alta concurrencia, quedando incluso por detrás de LMDeploy.
- Ollama: Presenta un comportamiento errático bajo 30 procesos concurrentes debido a su ejecución secuencial subyacente, provocando truncamientos prematuros de tokens (1539–1850 tokens) y falta de balanceo equitativo.

| Métrica / Escenario | Ollama | SGLang | vLLM | LMDeploy | TRT-LLM |
| --- | --- | --- | --- | --- | --- |
| 1 Usr: Velocidad (TPS) | 128.44 | 25.94 | 28.59 | 95.19 | 87.23 |
| 30 Usr: TPS por hilo | Secuencial | 22.10 – 22.69 | 26.35 – 27.41 | 66.29 – 72.67 | 69.97 – 70.55 |
| 30 Usr: Throughput Global | N/A | ~660 tok/s | ~790 tok/s | ~2.130 tok/s | ~2.115 tok/s |
| 30 Usr: TTFT | 0.0001 s | 0.0003 s | 0.097 – 0.162 s | < 0.100 s | 0.012 – 0.271 s |
| Estabilidad de Salida | Errática (trunca) | Alta (1991 tok) | Perfecta (1994 tok) | Excelente | Perfecta (2048 tok) |

## Recomendaciones para despliegue

- Uso individual y pruebas rápidas: Ollama es imbatible por facilidad de uso y velocidad punta en monousuario, pero desaconsejado para aulas.
- Producción y aulas de alta concurrencia: LMDeploy destaca como la mejor opción por su alto throughput global (~2.130 TPS) y excelente estabilidad en cargas masivas.

Entornos educativos con contextos compartidos: SGLang es ideal gracias a RadixAttention, optimizando drásticamente la latencia inicial cuando varios alumnos consultan sobre un mismo prompt base.

## Anexo: Metodología y funcionamiento del script benchmark.sh

El archivo `benchmark.sh` actúa como un auditor de telemetría y rendimiento para evaluar los motores de inferencia LLM en endpoints compatibles con la API de OpenAI. Este anexo detalla la metodología de evaluación aplicada durante el informe y el funcionamiento técnico interno de las pruebas.

## Metodología de las pruebas

- Pruebas unitarias (1 Usuario): Se ejecuta una única instancia del script para medir el rendimiento del motor en aislamiento, determinando la velocidad máxima de generación (TPS), la latencia al primer token (TTFT) y la latencia inter-token (ITL).
- Pruebas de concurrencia (30 Usuarios): Se utiliza la herramienta `xargs` (ej. `seq 30 | xargs -n 1 -P 30 ./benchmark.sh ...`) para simular un escenario de aula con 30 usuarios simultáneos realizando peticiones pesadas en paralelo. Esto permite auditar la estabilidad de la memoria VRAM, el balanceo de carga y el throughput global del servidor bajo estrés.
## Explicación técnica del script benchmark.sh

El script está desarrollado en Shell script e integra un bloque incrustado de Python 3 para el procesamiento de red y telemetría de precisión:

- Validación de entorno y parámetros: Comprueba la presencia de `python3` y `curl`, aceptando la URL del endpoint, el nombre del modelo y la clave API de forma configurable.
- Carga de trabajo (Prompt exigente): Envía una solicitud estructurada sobre arquitectura de sistemas operativos (memoria virtual, paginación multinivel, tablas invertidas, cálculo de overhead y código C) diseñada para exigir la generación continua de respuestas largas de hasta 2048 tokens.
- Streaming SSE y telemetría: Utiliza la API de Server-Sent Events (SSE) con `stream: True` e incluye la opción `include_usage: True`. Cronometra la llegada exacta del primer paquete (TTFT) y distingue entre tokens de contenido regular y tokens de razonamiento (útil para modelos como DeepSeek-R1).

Cálculo de métricas clave: Calcula dinámicamente la latencia TTFT (segundos al primer token), la velocidad de generación TPS (tokens por segundo durante el tiempo neto de decodificación) y la latencia Inter-Token Latency (ITL media en milisegundos entre cada token recibido).

Para más información de los resultados de las pruebas, ver el siguiente [documento](https://docs.google.com/document/d/1HhrJ-mIw1o2AtINDqXCUwnkJ_sCNoPZJLWA2_wdZwJ4/edit?usp=sharing)
