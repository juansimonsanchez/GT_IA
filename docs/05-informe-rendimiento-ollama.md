# Informe comparativo de rendimiento en Ollama

*Modelos: `gemma4:12b`, `gpt-oss:20b` y `deepseek-r1:14b`. Hardware: Intel Core i7 (14.ª gen), 32 GB DDR4-3200, NVMe PCIe 4.0 de 1 TB y NVIDIA RTX 5060 Ti de 16 GB. Datos: `bench_20261113_213003.csv` (36 ejecuciones, 3 repeticiones por modelo y prompt, contexto de 8192 y máximo de 512 tokens generados).*

## Resumen ejecutivo

- **`gpt-oss:20b` es el más rápido generando:** unos 93 tokens/s de media, pese a ser el modelo con más parámetros totales.
- **`gemma4:12b` queda en un punto intermedio**, con unos 79 tokens/s de media, aunque es el que más varía según el tipo de prompt y la longitud del contexto.
- **`deepseek-r1:14b` es el más lento**, con unos 43 tokens/s: aproximadamente la mitad que `gpt-oss:20b`.
- **Los tres caben por completo en la VRAM con contextos de hasta 16.000 tokens (100 % en GPU).** A 32.000 tokens, `deepseek-r1:14b` deja de caber. Los 16 GB de la tarjeta bastan para los tres en uso normal.
- **Las mediciones de generación son muy estables** (desviación típica inferior a 0,5 tokens/s dentro de cada prompt), así que las diferencias entre modelos son reales y no ruido.
- **En prefill (procesado del prompt) `gpt-oss:20b` también gana con claridad:** unos 3.400 tokens/s, más del doble que `gemma4:12b` (~1.600) y `deepseek-r1:14b` (~1.500-1.600). Con 8.000 tokens, empieza a responder en 2,2 s frente a unos 5 s de los otros dos.
- **Con contexto largo**, a 32.000 tokens la generación cae un 19 % en `gpt-oss:20b` (75 tokens/s), un 10 % en `gemma4:12b` (~62) y un 82 % en `deepseek-r1:14b` (7,6), que a esa longitud pasa parcialmente a la CPU.

## Velocidad de generación

Tokens por segundo (media de 3 ejecuciones por celda):

| Prompt | `gpt-oss:20b` | `gemma4:12b` | `deepseek-r1:14b` |
| --- | --- | --- | --- |
| Corto | 93,4 | 79,2 | 43,9 |
| Código | 93,5 | 87,4 | 43,7 |
| Largo | 93,0 | 77,6 | 43,7 |
| Prefill (contexto de ~1800-2200 tokens) | 91,5 | 72,1 | 41,6 |
| **Media global** | **92,9** | **79,1** | **43,2** |

Relación entre modelos: `gpt-oss:20b` es unas 2,15 veces más rápido que `deepseek-r1:14b` y unas 1,17 veces más rápido que `gemma4:12b`; `gemma4:12b` es unas 1,83 veces más rápido que `deepseek-r1:14b`.

Traducido a tiempo de espera, generar 512 tokens lleva aproximadamente 5,5 s con `gpt-oss:20b`, 6,5 s con `gemma4:12b` y 11,7 s con `deepseek-r1:14b`.

## Análisis por modelo

- **`gpt-oss:20b`.** Es prácticamente plano: entre 93,0 y 93,5 tokens/s en los tres prompts normales y solo baja a 91,5 con un contexto largo (una caída de aproximadamente el 2 %). Es coherente con una arquitectura de tipo *mixture-of-experts*, en la que solo se activa una fracción de los parámetros en cada token. Por eso, aunque ocupe más memoria que los otros dos, lee menos datos por token y genera más rápido.
- **`gemma4:12b`.** Muestra la mayor variabilidad entre prompts: 87,4 tokens/s con código, 79,2 con el prompt corto, 77,6 con el largo y 72,1 con contexto largo. Dentro de cada prompt es muy estable, así que la variación viene del contenido y del tamaño del contexto, no de ruido de medida. Con contexto largo pierde cerca de un 11 % respecto a los prompts normales, la mayor degradación de los tres.
- **`deepseek-r1:14b`.** Es muy constante (43,6 a 43,9 tokens/s) y baja un 5 % con contexto largo. Es un modelo denso de 14.000 millones de parámetros, así que cada token requiere leer todo el modelo de la memoria de la GPU. Con el ancho de banda de la 5060 Ti (unos 448 GB/s), un modelo de unos 9 GB cuantizado tiene un techo teórico cercano a los 50 tokens/s, y el resultado medido está en torno al 85-90 % de ese techo, lo que indica que la GPU está bien aprovechada.

## Qué dicen los números sobre el hardware

- **La velocidad de generación está limitada por el ancho de banda de la VRAM, no por la CPU ni la RAM del sistema.** Por eso el i7 y la memoria DDR4 a 3200 MHz no influyen aquí, siempre que el modelo quepa entero en la GPU, como ocurre en estos tres casos.
- **El NVMe solo afecta al tiempo de carga inicial del modelo**, que no forma parte de las métricas de este informe.
- **El margen de VRAM se agota con contextos muy largos.** Con contextos de decenas de miles de tokens el *KV cache* crece y puede empezar a desplazar capas a la RAM, como se comprueba en la sección de contexto largo: `deepseek-r1:14b` lo sufre a 32.000 tokens, mientras que `gpt-oss:20b` no.

## Importante: tokens/s no es lo mismo que rapidez de respuesta útil

`gpt-oss:20b` y `deepseek-r1:14b` son modelos de razonamiento: generan una cadena de pensamiento antes de la respuesta final, y esos tokens cuentan en las métricas. Se aprecia en los datos: en el prompt corto, `gpt-oss:20b` terminó en 357 tokens y `deepseek-r1:14b` en 225, mientras que en el resto de prompts muchas respuestas llegaron al tope de 512 tokens, posiblemente aún en pleno razonamiento. En uso real, el tiempo hasta una respuesta completa depende también de cuánto razonan, algo que este test no mide.

## Velocidad de prefill

`gpt-oss:20b` procesa el prompt a unos 3.400 tokens/s, más del doble que `gemma4:12b` y `deepseek-r1:14b`, que rondan los 1.500-1.600 tokens/s.

Tokens/s de prefill, con el tiempo medio hasta terminar de procesar el prompt entre paréntesis (3 ejecuciones por celda, cada una con un texto distinto):

| Tamaño del prompt | `gpt-oss:20b` | `gemma4:12b` | `deepseek-r1:14b` |
| --- | --- | --- | --- |
| ~1.000 tokens | 3.328 (0,31 s) | 1.550 (0,66 s) | 1.524\* (0,68 s) |
| ~2.000 tokens | 3.421 (0,57 s) | 1.571 (1,28 s) | 1.632 (1,25 s) |
| ~4.000 tokens | 3.443 (1,12 s) | 1.626 (2,44 s) | 1.579 (2,56 s) |
| ~8.000 tokens | 3.441 (2,21 s) | 1.630 (4,86 s) | 1.491 (5,42 s) |

\* En `deepseek-r1:14b` las dos primeras ejecuciones de 1.024 tokens fueron mucho más lentas (512 y 962 tokens/s), probablemente por calentamiento de la GPU tras cargar el modelo; la tabla usa solo la tercera. En el resto de celdas la desviación típica es inferior a 27 tokens/s, así que los resultados son estables.

Con un documento de unos 8.000 tokens, `gpt-oss:20b` empieza a responder en 2,2 s, `gemma4:12b` en 4,9 s y `deepseek-r1:14b` en 5,4 s. `gpt-oss:20b` y `gemma4:12b` mejoran ligeramente al crecer el prompt (un 3 % y un 5 % entre 1.000 y 8.000 tokens), mientras que `deepseek-r1:14b` pierde un 9 % entre 2.000 y 8.000 tokens (de 1.632 a 1.491). Con prompts largos, `gemma4:12b` queda por delante de `deepseek-r1:14b`; con 2.000 tokens están prácticamente empatados.

Los tamaños no son idénticos entre modelos (para el objetivo de 8.192 tokens, `gpt-oss:20b` procesó 7.616, `gemma4:12b` 7.919 y `deepseek-r1:14b` 8.083), porque cada uno tokeniza el mismo texto de forma distinta; por eso se compara en tokens/s. El texto es una mezcla aleatoria de palabras y no prosa real, aunque el coste del prefill depende del número de tokens y no del contenido. La generación con contexto largo se analiza en la sección siguiente.

## Generación con contexto largo

La generación se ralentiza al llenar el contexto en los tres modelos, y `deepseek-r1:14b` se desploma a 32.000 tokens porque deja de caber en la GPU.

Tokens/s de generación con el prompt ya cargado (media de 3 ejecuciones; entre paréntesis, la variación respecto al contexto corto):

| Tamaño del prompt | `gpt-oss:20b` | `gemma4:12b` | `deepseek-r1:14b` |
| --- | --- | --- | --- |
| ~0,5k tokens | 92,6 | 68,5 | 43,2 |
| ~4k tokens | 90,1 (−2,7 %) | 66,3 (−3,3 %) | 40,0 (−7,4 %) |
| ~8k tokens | 87,4 (−5,7 %) | 63,7 (−7,1 %) | 37,0 (−14,4 %) |
| ~16k tokens | 82,9 (−10,5 %) | 64,5 (−5,9 %) | 32,2 (−25,3 %) |
| ~32k tokens | 75,0 (−19,0 %) | 61,5 (−10,2 %) | 7,6 (−82,3 %) |

- **`gpt-oss:20b`** ocupa entre 12,7 y 12,8 GB en todos los tamaños, porque su *KV cache* crece muy poco. Se mantiene al 100 % en GPU y pierde un 19 % a 32.000 tokens.
- **`deepseek-r1:14b`** pasa de 9,0 GB con contexto corto a 12,2 GB con 16.000 tokens y a 16,0 GB con 32.000. En ese último caso solo el 93 % del modelo cabe en la GPU, el resto va a la CPU y la velocidad cae a 7,6 tokens/s. Con 16.000 tokens aún está al 100 % en GPU, aunque ya pierde un 25 %.
- **`gemma4:12b`** es el más estable en términos relativos (−10 % a 32.000 tokens), pero también el más irregular entre ejecuciones (desviación típica de hasta 3,5 tokens/s). La memoria que Ollama informa para este modelo (1,1 a 2,2 GB) parece incompleta para un modelo de 12.000 millones de parámetros, así que no se usa como dato; conviene comprobarla con `nvidia-smi`.

Procesar un prompt de 32.000 tokens tarda unos 11 s en `gpt-oss:20b`, 25 s en `gemma4:12b` y 34 s en `deepseek-r1:14b` (este último ya con parte del modelo en la CPU). En una tarjeta de 16 GB, `deepseek-r1:14b` rinde bien hasta unos 16.000 tokens; para más, habría que reducir el contexto o probar la cuantización del *KV cache* de Ollama (`OLLAMA_KV_CACHE_TYPE=q8_0`, que requiere `OLLAMA_FLASH_ATTENTION=1`), algo que no se ha medido aquí.

Las velocidades con contexto corto de este test coinciden con las del primer test en `gpt-oss:20b` y `deepseek-r1:14b`, pero en `gemma4:12b` son más bajas (68,5 frente a 79) porque su velocidad depende del contenido que genera; por eso las comparaciones se hacen dentro de cada test. Los tiempos de procesado del prompt se calculan con las ejecuciones 2 y 3, porque la primera tras cambiar de contexto es más lenta.

## Recomendaciones

- **Uso general y velocidad máxima:** `gpt-oss:20b`. Es el más rápido, mantiene la velocidad con contextos largos y cabe en la GPU.
- **Código y respuestas directas sin tanto razonamiento:** `gemma4:12b` es una buena alternativa, con unos 87 tokens/s en el prompt de código.
- **Razonamiento paso a paso con `deepseek-r1:14b`:** es utilizable (unos 43 tokens/s equivalen a una lectura fluida), pero es claramente el más lento; úsalo cuando su estilo de razonamiento aporte algo concreto.
- **Para completar el análisis**, conviene medir también la calidad de las respuestas y el tiempo total hasta la respuesta final, y la cuantización del *KV cache* para ampliar el contexto útil de `deepseek-r1:14b`.

**Documentos largos o RAG:** `gpt-oss:20b` es la opción más cómoda, porque procesa 8.000 tokens en 2,2 s frente a unos 5 s de `gemma4:12b` y `deepseek-r1:14b`.

**Contextos de más de 16.000 tokens:** `gpt-oss:20b` es la única opción que conserva casi toda su velocidad (75 tokens/s a 32.000 tokens); con `deepseek-r1:14b` conviene no pasar de unos 16.000 tokens en esta tarjeta.

## Anexo: método

Para cada modelo se hizo un calentamiento con carga del modelo y después 3 ejecuciones de cada uno de 4 prompts (corto, código, largo y texto largo para prefill), con `temperature=0`, semilla 42, `num_ctx=8192` y `num_predict=512`. La velocidad de generación se calcula con `eval_count / eval_duration` de la respuesta de Ollama. El porcentaje en GPU procede de `/api/ps`.

**Test de prefill.** Se usó un segundo script con un texto distinto en cada ejecución (para evitar la caché de prompt), tamaños objetivo de 1.024, 2.048, 4.096 y 8.192 tokens, 3 repeticiones por tamaño, `num_ctx=16384` y `num_predict=1`. La velocidad se calcula como `prompt_eval_count / prompt_eval_duration`.

**Test de contexto largo.** Un tercer script generó 256 tokens tras prompts de unos 512, 4.096, 8.192, 16.384 y 32.768 tokens, con 3 repeticiones por tamaño, un texto distinto en cada ejecución y `num_ctx` igual al tamaño objetivo más 1.280 tokens. En cada ejecución se registró el porcentaje del modelo en GPU y la memoria total según `/api/ps`.
