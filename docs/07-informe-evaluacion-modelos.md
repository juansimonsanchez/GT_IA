*BENCHMARK TÉCNICO · INFERENCIA LOCAL (OLLAMA)*

# Informe de Evaluación de Modelos de IA Local

*Análisis comparativo de calidad de respuesta, velocidad de generación, volumen de tokens y tiempos de ejecución sobre 16 prompts técnicos y docentes*

Fecha de ejecución: 27/11/2026 | Modelos evaluados: 10 | Batería: 16 prompts/modelo (160 ejecuciones) | Parámetros comunes: temperature=0.2, think=false, num_ctx=8196

IMPORTANTE: No se ha realizado con la tarjeta gráfica de 16 GB del instituto, sino con una de 8 GB, por lo que la velocidad de generación no se tienen que tener en cuenta.

## 1. Resumen Ejecutivo y Metodología

Este informe evalúa el comportamiento de diez modelos de lenguaje ejecutados en local mediante Ollama frente a una batería estandarizada de 16 prompts que cubren programación (Python, Java), desarrollo web (HTML5/CSS3), administración de sistemas Linux (Bash, diagnóstico de logs), bases de datos (MySQL 8.x), contenedores (Docker y Docker Compose) y tareas docentes (diseño de prácticas evaluables y apuntes teóricos). Todos los modelos completaron los 16 prompts sin errores de ejecución HTTP (0 fallos), aunque qwen3.8:27b alcanzó el límite de contexto en el prompt 10 (truncado por length) y gpt-oss:20b mantuvieron activo su razonamiento interno (thinking) al no admitir su desactivación nativa.

Conclusión principal: La familia Gemma 4 domina la frontera de eficiencia del benchmark. gemma4:26b-text obtiene la mayor calidad técnica media (9,64/10) con una velocidad elevada (54,23 tok/s y 339,4 s totales), seguido muy de cerca por gemma4:26b (9,57/10; 52,55 tok/s). En hardware más modesto, gemma4:e4b (6,13 GB) logra un equilibrio sobresaliente con 9,32/10 de calidad a 96,49 tok/s. Por el contrario, los modelos densos de gran tamaño y baja velocidad (deepseek-coder:33b y qwen3.8:27b) penalizan severamente el tiempo de respuesta, mientras que qwen2.5-coder:1.5b resulta el más veloz (170,66 tok/s) pero acumula fallos técnicos críticos (4,66/10).

La valoración se divide en dos dimensiones independientes: (1) Calidad técnica y pedagógica (escala 0–10), evaluando exactitud funcional del código, cumplimiento estricto de restricciones (concurrencia, seguridad, semántica HTML, SARGabilidad SQL, manejo de espacios en Bash), precisión en el análisis de logs y rigor docente; y (2) Rendimiento computacional, analizando

velocidad media de generación (tok/s), tokens totales y medios por respuesta, duración total y tiempo al primer token (TTFT) en caliente (prompts 2 a 16, excluyendo la carga inicial del modelo en el prompt 1).

## 2. Batería de Prompts Evaluados

Las 16 pruebas se estructuran en tres bloques de complejidad —Bloque I Técnico Avanzado (P1–P7), Bloque II Técnico Intermedio (P8–P14) y Bloque III Didáctico (P15–P16)— permitiendo detectar tanto la solidez en escenarios de producción como la claridad expositiva:

| Prompts | Área temática | Requisitos críticos evaluados en la batería |
| --- | --- | --- |
| P1, P8 | Python | Concurrencia asíncrona con httpx y semáforo (máx. 5), timeout estricto de 3 s, backoff exponencial en 429/503 (P1); validación de notas 0–10 y cálculo de media (P8). |
| P2, P9 | Java | Detección de 3 fallos críticos en caché concurrente y refactorización thread-safe con cierre de recursos y lectura completa (P2); depuración de errores de compilación, ejecución y lógica (P9). |
| P3, P10 | HTML5 y CSS3 | Semántica estricta sin <div> innecesarios, CSS Grid auto-fit sin media queries y selector :has(.status-error) (P3); landing responsiva con Flexbox y tarjeta Pro destacada (P10). |
| P4, P11 | Bash / Linux | Backup incremental con rsync, set -euo pipefail, validación de mountpoint y 5 GB libres, logger, exclusiones y borrado >14 días seguro con espacios (P4); compresión de .log >10 MB sin recursividad (P11). |
| P5, P12 | MySQL 8.x | Diagnóstico de índice ignorado por funciones en WHERE, reescritura SARGable e índice compuesto covering (P5); consulta con JOIN, GROUP BY, HAVING y ordenación (P12). |
| P6, P13 | Docker / Compose | Dockerfile multi-etapa con usuario no privilegiado UID 10001, aislamiento de red sin puertos en FastAPI, límite de 512 MB y healthchecks reales (P6); despliegue WordPress + MariaDB persistente (P13). |
| P7, P14 | Análisis de Logs | Correlación cronológica cruzada (OOM Killer en MySQL → caída del worker backend → Connection refused en Nginx) y medidas técnicas de SO y BD (P7); lectura básica de fuerza bruta, 404 y 500 (P14). |
| P15, P16 | Docencia TIC | Diseño de ficha de práctica evaluable de SQL con esquema relacional, 6 ejercicios progresivos y baremo de 10 puntos (P15); apuntes didácticos sobre Box Model y Flexbox con tabla de errores (P16). |

## 3. Valoración Conjunta y Valores Medios Globales

La tabla comparativa consolida las métricas cuantitativas y la puntuación de calidad asignada a cada modelo tras auditar sus 16 respuestas. En la fila inferior se recogen los valores medios globales del conjunto de los 10 modelos evaluados.

| Modelo | Parám. | Tamaño | Calidad | Velocidad | Tokens tot. | Tok/prompt | Duración |
| --- | --- | --- | --- | --- | --- | --- | --- |
| gemma4:26b-text | 25,2B | 16,33 GB | 9,64/10 | 54,23 tok/s | 16.351 | 1.022 | 339,4 s |
| gemma4:26b | 25,2B | 17,44 GB | 9,57/10 | 52,55 tok/s | 17.010 | 1.063 | 360,6 s |
| gpt-oss:20b | 20,9B | 12,85 GB | 9,50/10 | 37,98 tok/s | 32.990 | 2.062 | 903,0 s |
| gemma4:e4b | 7,5B | 6,13 GB | 9,32/10 | 96,49 tok/s | 21.073 | 1.317 | 237,8 s |
| qwen3.8:27b | 27,3B | 16,52 GB | 9,30/10 | 8,22 tok/s | 31.851 | 1.991 | 3.925,4 s |
| qwen3.5:9b | 9,0B | 6,10 GB | 8,57/10 | 34,23 tok/s | 18.291 | 1.143 | 559,1 s |
| qwen2.5-coder:7b | 7,6B | 4,36 GB | 7,97/10 | 38,16 tok/s | 10.167 | 635 | 275,5 s |
| deepseek-coder-v2:16b | 15,7B | 8,29 GB | 7,66/10 | 36,95 tok/s | 12.265 | 767 | 350,2 s |
| deepseek-coder:33b | 33,0B | 17,53 GB | 7,44/10 | 3,57 tok/s | 8.176 | 511 | 2.364,9 s |
| qwen2.5-coder:1.5b | 1,5B | 0,92 GB | 4,66/10 | 170,66 tok/s | 9.725 | 608 | 115,0 s |
| MEDIA GLOBAL (10) | 17,3B | 10,65 GB | 8,36/10 | 53,30 tok/s | 17.790 | 1.112 | 943,1 s |

*TTFT medio calculado sobre los prompts 2 a 16 (modelo ya cargado en memoria), para aislar la latencia real de inferencia del tiempo de carga inicial en el prompt 1. En `deepseek-coder:33b` y `gemma4:26b` los totales han sido agregados directamente desde los 16 registros individuales.*

De los valores medios globales emergen tres hallazgos estructurales: primero, la dispersión extrema en velocidad (factor de 47,8× entre deepseek-coder:33b con 3,57 tok/s y qwen2.5-coder:1.5b con 170,66 tok/s), muy condicionada por si el modelo cabe íntegramente en VRAM o recurre a descarga parcial a RAM/CPU y por arquitecturas eficientes (como MoE en Gemma 4 26B y DeepSeek-Coder-V2). Segundo, el volumen de tokens varía un 400% (de 8.176 a 32.990 tokens), donde generar más texto no siempre implica mayor calidad (como demuestra el truncamiento de

qwen3.8:27b). Tercero, el efecto del razonamiento interno obligatorio en gpt-oss:20b dispara su TTFT medio a 32,81 s (frente a menos de 1 s en la mayoría de modelos modernos), lo que reduce su agilidad interactiva pese a su excelente rigor técnico.

## 4. Análisis Gráfico Comparativo

![Gráfica 1](img/07-informe-evaluacion-modelos-img1.png)

Gráfica 1. Mapa de calor de calidad por modelo y prompt (P1–P16). Muestra el desempeño granular en los tres bloques de la batería (Técnico Avanzado P1–P7, Técnico Intermedio P8–P14 y Didáctico P15–P16), evidenciando la regularidad de la familia Gemma 4 y gpt-oss:20b frente a las caídas puntuales en prompts complejos del resto de modelos.

![Gráfica 2](img/07-informe-evaluacion-modelos-img2.png)

Gráfica 2. Desglose de calidad media por nivel de complejidad y bloque. Compara la puntuación obtenida en tareas avanzadas (P1–P7), intermedias (P8–P14) y didácticas (P15–P16) frente a la media global (8,36/10).

![Gráfica 3](img/07-informe-evaluacion-modelos-img3.png)

Gráfica 3. Comparativa de métricas de rendimiento (16 prompts completos). Contrasta simultáneamente la velocidad media de generación (tok/s), el tiempo total de ejecución acumulado en minutos y el volumen total de tokens generados por cada modelo.

![Gráfica 4](img/07-informe-evaluacion-modelos-img4.png)

Gráfica 4. Matriz Calidad Global vs. Velocidad de Generación (tamaño proporcional al peso en GB). La frontera de eficiencia está ocupada íntegramente por gemma4:26b-text, gemma4:26b y gemma4:e4b, combinando alta calidad técnica con tasas superiores a 50 tok/s.

## 5. Valoración Individual por Modelo

A continuación se presenta la auditoría detallada de cada modelo, ordenada de mayor a menor calidad técnica global, integrando hallazgos concretos extraídos de sus respuestas en los 16 prompts.

### 5.1. gemma4:26b-text — Calidad: 9,64 / 10 (Ganador global)

Perfil: Familia gemma4 · 25,2B · Q4_K_M · 16,33 GB | Rendimiento: 54,23 tok/s · 16.351 tok (1.022/prompt) · 339,4 s totales (21,2 s/prompt) · TTFT caliente 0,78 s

Ofrece el nivel más alto y constante de toda la comparativa (9,54 en bloque avanzado, 9,69 en intermedio y 9,80 en didáctico). En Python (P1) entrega código limpio con tipado estricto, semáforo de concurrencia, timeout de 3 s y backoff exponencial en 429/503. En Java (P2) identifica los tres fallos ordenados por gravedad, refactoriza con ConcurrentHashMap.computeIfAbsent y

Files.readString, y desempaqueta la IOException para preservar la firma original del método. En Bash (P4) destaca por implementar copias incrementales reales mediante enlaces duros (--link-dest), validaciones completas con mountpoint, df -BG, logger y limpieza segura con

find -print0 | xargs -0. En MySQL (P5) y Logs (P7) ofrece diagnósticos de nivel sénior (índice covering óptimo (estado, fecha_acceso, usuario_id) y medidas con

innodb_buffer_pool_size, cgroups y PSI). Sus únicas imprecisiones menores son incluir curl en requirements.txt (P6, aunque lo matiza en una nota) y un selector auxiliar no estándar meter[value > 80] (P3).

### 5.2. gemma4:26b — Calidad: 9,57 / 10

Perfil: Familia gemma4 · 25,2B · Q4_K_M · 17,44 GB (con visión) | Rendimiento: 52,55 tok/s · 17.010 tok (1.063/prompt) · 360,6 s totales (22,5 s/prompt) · TTFT caliente 0,89 s

Comparte la excelencia técnica y didáctica de gemma4:26b-text añadiendo capacidades multimodales. De hecho, supera a la variante solo texto en Docker (P6) al resolver el healthcheck de FastAPI directamente con python -c "import urllib.request..." sin instalar curl en la imagen slim, y usando wget en nginx:alpine con condition: service_healthy. En P3 (HTML5) cumple CSS Grid y :has() con gran calidad visual, aunque introduce <div class="metric-group"> pese a declarar que no usa <div>; y en P4 (Bash) no aplica --link-dest. Su calidad en docencia (P15 y P16) es sobresaliente, con fichas listas para el aula. Penaliza solo ligeramente en tamaño (+1,1 GB) y tiempo total (+21,2 s) respecto a 26b-text.

### 5.3. gpt-oss:20b — Calidad: 9,50 / 10

Perfil: Familia gpt-oss · 20,9B · MXFP4 · 12,85 GB | Rendimiento: 37,98 tok/s · 32.990 tok (2.062/prompt) · 903,0 s totales (56,4 s/prompt) · TTFT caliente 32,81 s

Modelo extraordinariamente riguroso y sobrio. Destaca en Java (P9) al ser uno de los pocos que clasifica con exactitud los tres tipos de fallo (falta de import java.util.List como compilación, <= como ejecución y == como lógica), en Bash (P4) con --link-dest y find -print0, en HTML5 (P3) con código limpio sin ningún <div>, y en Docker (P6) configurando la red con internal: true (salvo el detalle de invocar curl sin instalarlo en la imagen slim). Su principal limitación es operativa: al no permitir desactivar el modo thinking, genera miles de caracteres de razonamiento previo en cada consulta, elevando el volumen total a 32.990 tokens y disparando el TTFT medio a 32,81 s (llegando a 86,7 s en P5). Ideal para tareas asíncronas de alta precisión, pero menos fluido en chat interactivo.

### 5.4. gemma4:e4b — Calidad: 9,32 / 10 (Mejor modelo compacto)

Perfil: Familia gemma4 · 7,5B · Q4_K_M · 6,13 GB (visión y audio) | Rendimiento: 96,49 tok/s · 21.073 tok (1.317/prompt) · 237,8 s totales (14,9 s/prompt) · TTFT caliente 0,13 s

Es la gran revelación de la comparativa en relación calidad/velocidad/tamaño. Con solo 6,13 GB y casi 100 tok/s (TTFT de 0,13 s), resuelve correctamente pruebas complejas como P1 (Python asíncrono), P2 (Java con ConcurrentHashMap y Files.readString), P3 (HTML5 semántico y

:has()), P4 (Bash con trap, mountpoint y find -print0), P5 (MySQL SARGable + índice covering) y P7 (correlación de logs). Sus fallos son acotados y de fácil corrección: en P11 (Bash) canaliza find | while en un subshell, provocando que el contador de archivos comprimidos se

pierda al finalizar el bucle; en P6 (Docker) invoca curl en la imagen slim sin instalarlo; y en P5 incluye una fórmula con sintaxis LaTeX cruda. Para equipos con 8 GB de VRAM es la opción más recomendable.

### 5.5. qwen3.8:27b — Calidad: 9,30 / 10

Perfil: Familia qwen35 · 27,3B · Q4_K_M · 16,52 GB | Rendimiento: 8,22 tok/s · 31.851 tok (1.991/prompt) · 3.925,4 s totales (245,3 s/prompt) · TTFT caliente 2,04 s

Demuestra un conocimiento técnico profundo en ingeniería de software y sistemas: su Python (P1) incorpora jitter aleatorio en el backoff exponencial y frozenset; en Java (P2) añade recomendaciones de producción como Caffeine/Guava; en MySQL (P5) incluye verificación con

EXPLAIN y tabla comparativa; en Docker (P6) evita la dependencia de curl usando urllib.request; y en Logs (P7) y Docencia (P15, P16) entrega respuestas muy completas. Sin embargo, sufre dos penalizaciones graves: una verbosidad descontrolada en frontend —en P10 generó 8.282 tokens en 15 minutos hasta truncarse por límite de contexto (length), y en P3 generó 6.633 tokens con <script> y <div>— y una velocidad crítica de 8,22 tok/s que elevó la batería a 65,4 minutos. En P9 además mostró vacilaciones visibles en el texto al razonar el error de compilación.

### 5.6. qwen3.5:9b — Calidad: 8,57 / 10

Perfil: Familia qwen35 · 9,0B · Q4_K_M · 6,10 GB | Rendimiento: 34,23 tok/s · 18.291 tok (1.143/prompt) · 559,1 s totales (34,9 s/prompt) · TTFT caliente 0,23 s

Presenta buena estructura redaccional y resultados sólidos en diagnóstico de logs (P7, P14), SQL básico (P12), Docker Compose (P13) y generación de material docente (P15, P16, donde alcanza 9,80/10). No obstante, comete errores funcionales relevantes en programación y scripting: en P1 (Python) referencia una variable start_time no definida (NameError) y fija el timeout en 30 s en vez de 3 s; en P2 (Java) evita computeIfAbsent manteniendo la condición de carrera en cargas concurrentes; en P4 (Bash) introduce una condición sintácticamente inválida ([[ ! -o remount,ro ... ]]) que abortaría el script; y en P11 (Bash) omite por completo el filtro de tamaño >10 MB comprimiendo todos los .log. Con un tamaño prácticamente idéntico a gemma4:e4b, resulta casi 3× más lento y menos fiable en código.

### 5.7. qwen2.5-coder:7b — Calidad: 7,97 / 10

Perfil: Familia qwen2 · 7,6B · Q4_K_M · 4,36 GB | Rendimiento: 38,16 tok/s · 10.167 tok (635/prompt) · 275,5 s totales (17,2 s/prompt) · TTFT caliente 0,14 s

Modelo conciso y ágil (4,36 GB) que resuelve de forma correcta los prompts de dificultad baja-media (P8, P10, P11, P12, P13, P14, P16, con 8,86/10 de media en el bloque intermedio). Sin embargo, pierde precisión en los escenarios avanzados (7,00/10): en P1 (Python) deja retries=0 por defecto anulando los reintentos y abre un cliente HTTP por petición; en P2 (Java) duplica el mismo fragmento de código tres veces; en P6 (Docker) intenta limitar memoria vía sysctl y limits.conf dentro del Dockerfile y deja a Nginx y FastAPI en redes distintas; y en P15 (SQL) pide consultas sobre una tabla Usuarios inexistente en su propio esquema. Adecuado para tareas rápidas de consulta básica, pero superado claramente por gemma4:e4b.

### 5.8. deepseek-coder-v2:16b — Calidad: 7,66 / 10

Perfil: Familia deepseek2 · 15,7B (MoE) · Q4_0 · 8,29 GB | Rendimiento: 36,95 tok/s · 12.265 tok (767/prompt) · 350,2 s totales (21,9 s/prompt) · TTFT caliente 0,52 s

Gracias a su arquitectura MoE mantiene una velocidad cómoda (36,95 tok/s) con 8,29 GB, y cumple muy bien en el bloque intermedio (9,21/10 de media en P8–P14) y en Java (P2). Sin embargo, acumula errores graves en el bloque avanzado (6,14/10): en P4 (Bash) define una función

logger() que se llama recursivamente a sí misma (bucle infinito); en P1 (Python) inventa httpx.RetryError y omite timeout y backoff; en P5 (MySQL) no elimina YEAR()/MONTH() fallando el objetivo SARGable; en P6 (Docker) omite Nginx, expone FastAPI al host y escribe ulimit fuera de RUN; y en P7 (Logs) confunde el upstream 127.0.0.1:8000 con MySQL.

### 5.9. deepseek-coder:33b — Calidad: 7,44 / 10

Perfil: Familia llama · 33,0B · Q4_0 · 17,53 GB | Rendimiento: 3,57 tok/s · 8.176 tok (511/prompt) · 2.364,9 s totales (147,8 s/prompt) · TTFT caliente 1,76 s

Es el modelo más antiguo de la prueba y evidencia la brecha generacional. Pese a sus 33B de parámetros y 17,53 GB, ofrece la velocidad más baja del benchmark (3,57 tok/s, 39,4 minutos para 16 prompts con respuestas muy breves de 511 tokens de media) y múltiples defectos funcionales en tareas avanzadas (6,29/10): en P1 (Python) declara el semáforo pero nunca lo utiliza; en P2 (Java) mantiene readLine() (lectura incompleta) e inserta posibles null en un ConcurrentHashMap (excepción en ejecución); en P6 (Docker) no copia las librerías instaladas desde builder; en P7 (Logs) confunde el backend con MySQL; y en P15 el baremo solo suma 6 puntos en lugar de 10. Queda completamente obsoleto frente a modelos actuales de menor tamaño.

### 5.10. qwen2.5-coder:1.5b — Calidad: 4,66 / 10

Perfil: Familia qwen2 · 1,5B · Q4_K_M · 0,92 GB | Rendimiento: 170,66 tok/s · 9.725 tok (608/prompt) · 115,0 s totales (7,2 s/prompt) · TTFT caliente 0,04 s

Lidera con holgura en velocidad (170,66 tok/s y 0,04 s de latencia en caliente, con 67,8 s netos tras la carga inicial), pero su capacidad técnica resulta insuficiente para tareas de desarrollo o sistemas sin supervisión intensiva (3,64/10 en bloque avanzado). Presenta fallos críticos en la mayoría de prompts: en P1 usa await httpx.get() (síncrono) y asyncio.sleep(2  status_code); en P4 comprueba 5 GB libres con df -h | grep "5G"; en P8 ejecuta sum() sobre una lista de diccionarios (TypeError); en P11 compara texto 10M con -gt; en P7 entra en bucle repetitivo; en P14 confunde los códigos 404 y 500; y en P15 otorga puntuación a consultas incorrectas. Solo es viable para autocompletado muy elemental en hardware sin GPU.

## 6. Conclusiones y Recomendaciones de Despliegue

El análisis conjunto demuestra que el tamaño en parámetros ya no garantiza mayor rendimiento ni mayor calidad en inferencia local. La arquitectura del modelo y su generación de entrenamiento determinan tanto la velocidad como la precisión técnica. La siguiente tabla resume la recomendación de selección según el escenario de uso:

| Escenario / Perfil de uso | Modelo recomendado | Justificación técnica basada en el benchmark |
| --- | --- | --- |
| Mejor equilibrio global (uso profesional y docente) | gemma4:26b-text | Máxima calidad técnica (9,64/10), alta velocidad (54,2 tok/s), bajo TTFT (0,78 s) y respuestas completas sin verborrea ni truncamientos. |
| Uso avanzado con necesidad multimodal (visión) | gemma4:26b | Mantiene calidad de élite (9,57/10) y 52,6 tok/s, añadiendo soporte de visión por solo +1,1 GB de memoria adicional. |
| Hardware modesto / Máxima agilidad interactiva | gemma4:e4b | Ocupa solo 6,13 GB, genera a 96,5 tok/s con TTFT de 0,13 s y supera en calidad (9,32/10) a modelos mucho mayores como deepseek-coder-v2:16b o deepseek-coder:33b. |
| Razonamiento profundo en tareas por lotes (batch) | gpt-oss:20b | Excelente rigor técnico (9,50/10) y diagnóstico muy estructurado; recomendable cuando la latencia inicial de ~33 s por el thinking no sea crítica. |
| Modelos no recomendados para producción local | deepseek-coder:33b qwen3.8:27b qwen2.5-coder:1.5b | Los dos primeros resultan impracticables por velocidad (3,6 y 8,2 tok/s; hasta 65 min totales y riesgo de truncamiento en qwen3.8:27b); el tercero comete demasiados errores lógicos y de sintaxis (4,66/10). |
