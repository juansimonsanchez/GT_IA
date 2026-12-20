# FASE DE PRUEBAS DE MODELOS

![Imagen 1](img/06-fase-pruebas-modelos-img1.png)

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

En la carpeta Ollama tenemos el docker-compose para levantar a modo de prueba OpenWebUI con Ollama. No hay persistencia de datos, pero nos sirve para hacer pruebas de modelos- Se deberían de generar prompts, probarlo con distintos modelos y analizar el resultado.

## 2. OpenwebUI + Ollama

```bash
# para ver contenedores actuales y ver el motor activo
sudo docker ps 
```

![Imagen 2](img/06-fase-pruebas-modelos-img2.png)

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

![Imagen 3](img/06-fase-pruebas-modelos-img3.png)

Ollama no necesita reservar memoria de la tarjeta gráfica por lo que permite modelos más grandes pero con el riesgo de quedarse sin memoria. Si se produce esa circunstancia empieza a utilizar la memoria RAM y la velocidad cae en picado

## 3. Prueba de modelos

### 3.1. Introducción

Podemos probar modelos para ver los que mejor se adaptan a nuestras necesidades (programacion, sistemas/scripting, bases de datos, redes….)

Dependiendo de la VRAM que dispongamos tendremos que plantearnos lo siguiente:

- Un modelo más grande con contextos pequeños
- Un modelo más pequeño con contextos más grandes
- Varios modelos (especializado en informatica con o sin razonamiento, uno pequeño para autocompletado en VSC, modelo de visión para análisis de imágenes o capturas de pantalla) y ajustanto al contexto más grande

Los modelos de IA local de pesos abiertos (*open-weights*) más destacados en informática —incluyendo las últimas generaciones con capacidades multimodales (visión + código/sistemas) como Gemma 4 o Qwen 3 VL— se organizan según su especialidad y consumo aproximado de memoria en cuantización de 4 bits (Q4_K_M / AWQ):

### 3.2. Modelos Multimodales para Informática

| Modelo | Tamaño (Parámetros) | VRAM aprox. (Q4_K_M) | Descripción y puntos fuertes en informática |
| --- | --- | --- | --- |
| Gemma 4 (Google) | E2B, E4B, 12B Unified, 26B-A4B (MoE), 31B | ~8.5 GB (12B) / ~15.5 GB (26B MoE) / ~19 GB (31B) | Arquitectura multimodal nativa (texto, imagen, audio y vídeo) con hasta 256k tokens de contexto. Sobresale leyendo diagramas de arquitectura, interpretando trazas en capturas de pantalla y generando código (80% en *LiveCodeBench v6* en su versión 31B). La versión 12B Unified y la 26B-A4B (Mixture-of-Experts que solo activa 4B por token) rinden de forma excepcional en gráficas de 16 GB de VRAM. |
| Qwen 3 VL (y Qwen 2.5 VL) | 2B, 7B, 30B-A3B (MoE), 32B, 72B | ~5.5 GB (7B) / ~18 GB (30B MoE / 32B) | El referente en visión artificial abierta y OCR técnico. Es capaz de leer esquemas de bases de datos complejos en imagen y pasarlos directamente a DDL (`CREATE TABLE`), convertir capturas de diseños en código frontend funcional o analizar flujos de vídeo. Su variante *Qwen3-VL-30B-A3B-Thinking* añade razonamiento paso a paso sobre imágenes técnicas. |
| Mistral Small 3.1 / Pixtral | 12B (Pixtral) / 24B (Small 3.1) | ~8 GB (12B) / ~14.5 GB (24B) | Modelo multimodal de baja latencia con ventana de 128k tokens. Muy fuerte en llamadas a funciones (*function calling*/agentes), extracción estructurada en JSON a partir de capturas de documentos o logs visuales, y generación limpia de scripts en Python y Bash. |
| Gemma 3 (Google) | 4B, 12B, 27B | ~3.5 GB (4B) / ~8 GB (12B) / ~16.5 GB (27B) | Utiliza un codificador visual SigLIP con técnica *Pan & Scan* para no perder nitidez en capturas de pantalla panorámicas o texto pequeño en terminales. Sigue siendo una alternativa muy ligera y estable para combinar visión y programación general. |

Ideales cuando además de programar o administrar sistemas necesitas pasarle al modelo capturas de errores de consola, diagramas Entidad-Relación (E-R), topologías de red, bocetos de interfaces web (UI a HTML/CSS) o documentación técnica en PDF/imagen.2. Programación Pura, Scripting (Bash/Python) y Administración de Sistemas

### 3.3. Modelos de texto

entrenados de forma intensiva en repositorios de código, lectura de logs, despliegue de contenedores (Docker, Compose), configuración de servicios en Linux y autocompletado en IDEs.

| Modelo | Tamaño (Parámetros) | VRAM aprox. (Q4_K_M) | Descripción y puntos fuertes |
| --- | --- | --- | --- |
| Qwen 2.5 Coder / Qwen 3 Coder | 7B, 14B, 32B (2.5) / 30B-A3B MoE (3.0) | ~5.5 GB (7B) / ~9.5 GB (14B) / ~18.5 GB (30B/32B) | La familia reina en código local. Qwen 2.5 Coder (7B y 14B) sigue siendo imbatible en modelos densos para 8 GB y 16 GB de VRAM. Por su parte, Qwen 3 Coder (30B-A3B) usa arquitectura MoE (30.5B totales, pero solo activa 3.3B por token), ofreciendo calidad de modelo grande a una velocidad de generación altísima en Bash, Python y desarrollo web. |
| Codestral (Mistral) | 22B | ~13-14 GB | Diseñado específicamente para ingeniería de software y tareas *Fill-in-the-Middle* (autocompletado dentro del editor). Destaca en refactorización, generación de tests unitarios y soporte para más de 80 lenguajes de programación. |
| DeepSeek-Coder-V2 Lite | 16B (MoE: 2.4B activos) | ~10 GB | Arquitectura *Mixture-of-Experts* ultra rápida. Al activar solo 2.4B de parámetros por cada token generado, vuela en GPUs de gama media. Muy fiable en sintaxis de administración de sistemas Linux, redes y depuración de scripts. |
| Llama 3.1 / 3.3 | 8B, 70B | ~5.5 GB (8B) / ~42 GB (70B) | Excelentes todoterrenos para construir agentes locales, encadenar herramientas (*tool calling*), formatear salidas estrictas en YAML/JSON y explicar errores de configuración del sistema operativo. |

### 3.3. Razonamiento Lógico, Auditoría de Seguridad y Arquitectura

Modelos con cadena de pensamiento (*Chain-of-Thought* / *Thinking*). Antes de dar la respuesta, reflexionan internamente para detectar fallos lógicos, condiciones de carrera, vulnerabilidades de seguridad (inyecciones SQL, permisos en scripts) o problemas de normalización en bases de datos.

Codersera

| Modelo | Tamaño (Parámetros) | VRAM aprox. (Q4_K_M) | Descripción y puntos fuertes |
| --- | --- | --- | --- |
| Qwen 3 (Modo Thinking) / QwQ | 14B, 30B-A3B (MoE), 32B | ~9.5 GB (14B) / ~18.5 GB (30B/32B) | Los modelos Qwen 3 integran un modo dual que permite activar o desactivar el razonamiento profundo bajo demanda (`thinking` / `non-thinking`). Ideales para auditar código paso a paso, diseñar arquitecturas o resolver algoritmos complejos. |
| DeepSeek-R1 (Distill) | 7B, 8B, 14B, 32B | ~5.5 GB (7B/8B) / ~9.5 GB (14B) | Destilaciones del modelo de razonamiento R1 sobre bases Qwen y Llama. Muy eficaces para diseñar *triggers*, procedimientos almacenados complejos o auditar scripts de *hardening* en busca de errores sutiles. |
| Phi-4 (Microsoft) | 14B | ~9.5 GB | Entrenado con datos sintéticos de altísima calidad enfocados en lógica formal, matemáticas y STEM. Ofrece una precisión algorítmica propia de modelos del doble de su tamaño. |

### 3.4. Qué elegir según la memoria de tu tarjeta gráfica (VRAM)

- Para 8 GB de VRAM (ej. portátiles):
  - *Multimodal (Visión + Código/Diagramas): *Qwen 3 VL 7B (o Gemma 4 E4B si necesitas dejar aún más margen de memoria libre).
  - *Código, Scripts y SQL: *Qwen 2.5 Coder 7B o XiYanSQL 7B.
- Para 16 GB de VRAM (estaciones de trabajo de 16 GB):
  - *Multimodal (Visión + Código/Diagramas): *Gemma 4 12B Unified (corre holgado con muchísimo contexto en Q4/Q5) o Gemma 4 26B-A4B (MoE) ajustando la cuantización a 4 bits; Mistral Small 3.1 (24B) en cuantización IQ4_XS también entra justo en 16 GB.
  - *Código, Razonamiento y SQL: *Qwen 2.5 Coder 14B para respuesta inmediata, y Qwen 3 14B (o DeepSeek-R1-Distill-14B) para auditoría de código y diseño lógico paso a paso.
### 3.5. Otros modelos de 7B a 14B Q4/Q8

Para que un modelo quepa en 16 GB y deje espacio libre para el contexto y el sistema operativo, debes buscar arquitecturas de entre 7.000 y 14.000 millones de parámetros con cuantización (compresión).

- DeepSeek-R1-Distill-Qwen-14B (Cuantizado a Q4 o Q5): Es la joya de la corona para 16 GB. Es un modelo destilado que utiliza las técnicas de razonamiento avanzadas de DeepSeek sobre la base de Qwen. Te dará ese extra de lógica algorítmica que destaca en LiveCodeBench, metiéndose en tu gráfica a coste de una velocidad de generación ligeramente menor debido a los tokens de pensamiento.
- Qwen2.5-Coder-7B (En precisión nativa de 16 bits o Q8): Si buscas velocidad pura de escritura y autocompletado en tu editor de código (tipo Copilot), este modelo cabe entero en 16 GB sin apenas compresión. Su rendimiento en Python es excepcionalmente alto para su tamaño.
- Llama-3.1-8B-Instruct (o variantes de código como CodeLlama): Una opción muy sólida y estable, aunque en las pruebas puras de LiveCodeBench suele quedar un paso por detrás de la familia Qwen/DeepSeek en tareas de programación competitiva.

A continuación dejo una lista más detallada de modelos que se pueden probar:

- Qwen2.5-Coder-14B-Instruct (Cuantizado a Q4_K_M o Q5_K_M): Si el modelo de 7B en Q8 te da velocidad, el de 14B en 4/5 bits (~9.5 - 11 GB de VRAM) te da una capacidad de comprensión arquitectónica superior sin recurrir a la latencia de los modelos de razonamiento. Es probablemente el mejor modelo "no-pensante" para 16 GB: resuelve consultas SQL complejas, scripts de Bash y refactorizaciones grandes al instante, dejando entre 5 y 6 GB libres para una ventana de contexto amplia (32k tokens).
- Qwen3-14B (Cuantizado a Q4_K_M o Q5_K_M): La evolución directa con modo híbrido. Permite alternar dinámicamente entre un modo de respuesta directa (rápido, ideal para consultas de sintaxis o comandos Linux) y un modo *Thinking* (razonamiento paso a paso similar a DeepSeek-R1 para depurar lógica compleja o auditar seguridad), teniendo dos herramientas en un único archivo de pesos (~9.5 GB).
- Phi-4-14B (Cuantizado a Q4_K_M o Q6_K): La apuesta de Microsoft entrenada con datos sintéticos de altísima densidad. Ocupa unos ~9.5 GB en Q4 y destaca por una lógica formal y matemática sobresaliente. En generación de algoritmos puros, estructuras de datos en Python y resolución de problemas lógicos, compite de tú a tú con modelos de más de 30B parámetros.
- DeepSeek-Coder-V2-Lite-Instruct (16B MoE en Q4_K_M o Q5_K_M): Aunque nominalmente tiene 16B de parámetros (~10 GB en VRAM), utiliza una arquitectura *Mixture-of-Experts* (MoE) que solo activa 2.4B de parámetros por cada token generado. Esto significa que obtienes la sabiduría técnica de un modelo mediano pero a la velocidad de inferencia brutal de un modelo de 2B-3B.
### 3.6. Modelos de Visión Pequeños

Para pasarle al modelo un recorte de pantalla con una traza de error, un diagrama Entidad-Relación o una maqueta web sin saturar los 16 GB de VRAM (incluso pudiendo convivir en memoria con otro modelo pequeño):

- Qwen2.5-VL-7B-Instruct / Qwen3-VL-7B (En Q4_K_M o Q8_0): (~5.5 GB en Q4 / ~8.5 GB en Q8). Es el rey indiscutible del OCR técnico en tamaño compacto. Lee texto diminuto en capturas de terminales Linux sin inventar caracteres, interpreta diagramas de red o esquemas de bases de datos en imagen para convertirlos a código SQL (`CREATE TABLE`), y transforma capturas de interfaces en HTML/CSS con una precisión asombrosa.
- Gemma-4-E4B-it (o Gemma-3-4B-it en Q8_0): (~3.5 GB en Q4 / ~5 GB en Q8). Un modelo multimodal nativo ultraligero que vuela en VRAM. Es perfecto para tenerlo cargado casi permanentemente con un consumo mínimo: le pasas una captura de un fallo de configuración o una tabla y te extrae los datos en JSON o te explica el error al instante. *(Si buscas el salto de calidad dentro de tus 16 GB para tareas visuales pesadas, su hermano mayor Gemma-4-12B en Q4_K_M ocupa ~8.5 GB y ofrece un nivel de detalle espectacular).*
- Llama-3.2-11B-Vision-Instruct (En Q4_K_M): (~7.5 GB). Muy sólido cuando lo que necesitas no es solo transcribir código de una imagen, sino que el modelo razone sobre un flujo visual (por ejemplo, explicar un diagrama de arquitectura de contenedores o interpretar gráficas de rendimiento del sistema).
- MiniCPM-V-2.6 (8B en Q4_K_M): (~5.5 GB). Basado en SigLIP y Qwen, destaca por su altísima eficiencia procesando imágenes de alta resolución y relaciones de aspecto extremas (como capturas verticales largas de logs o páginas web completas) con muy pocos tokens visuales.
### 3.7. Modelos Pequeños para Autocompletado

Para el autocompletado en tiempo real mientras escribes (*Fill-in-the-Middle* o FIM), el requisito crítico no es la capacidad de charlar, sino una latencia hasta el primer token (TTFT) casi nula (menos de 200 ms). Un modelo de 7B a veces puede sentirse ligeramente pesado al teclear rápido, por lo que los modelos de 1.5B a 3B en alta precisión (Q8 o FP16) son la jugada maestra, y además te permiten tenerlos cargados en la VRAM a la vez que tu modelo principal de 14B:

- Qwen2.5-Coder-1.5B-Base / Instruct (En Q8_0 o FP16 nativo): Ocupa apenas ~1.8 GB (Q8) o ~3 GB (FP16). Es el estándar de oro actual para configurar en la sección `tabAutocompleteModel` de extensiones como *Continue*. Predice la siguiente línea de Python, cierres de bucles, sintaxis SQL o bloques de Docker Compose de forma instantánea mientras tecleas, sin que notes ningún tirón.
- Qwen2.5-Coder-3B (En Q8_0): Ocupa ~3.5 GB. Si trabajas en solitario con el editor o quieres un autocompletado con más contexto (capaz de intuir funciones enteras de varias líneas basándose en el resto del archivo abierto), el salto de 1.5B a 3B se nota mucho en inteligencia manteniendo una velocidad de respuesta inmediata en tu gráfica.
- StarCoder2-3B (En Q8_0): Ocupa ~3.5 GB. Entrenado específicamente para tareas FIM sobre cientos de lenguajes e infraestructura como código. No sirve para chatear, pero completando estructuras repetitivas, archivos de configuración de Linux, YAML o scripts de administración es extremadamente fiable y rápido.
- DeepSeek-Coder-1.3B-Base (En Q8_0 o FP16): Ocupa ~1.5 GB - 2.6 GB. Una alternativa ultraligera clásica si quieres dejar prácticamente toda la VRAM libre para un modelo principal de 14B con un contexto gigante y que el autocompletado consuma lo mínimo
### 4. Ejemplos de prompts

Prompt para Bases de datos:

"Actúa como un Administrador de Bases de Datos senior. Escribe un script SQL completo para MySQL 8 que implemente la base de datos de un hospital. Requisitos:

- Crea 5 tablas relacionadas: Especialidades, Medicos, Pacientes, Citas e Historial_Medico. Usa claves primarias, foráneas (ON DELETE CASCADE) y tipos de datos óptimos.
- Escribe comandos INSERT INTO para añadir exactamente 10 registros ficticios y realistas en CADA UNA de las 5 tablas.
- Añade comentarios SQL explicativos antes de cada tabla. No resumas ni recortes la respuesta. Genera todo el código completo de principio a fin."

Prompt para sistemas operativos o seguridad

Actúa como un Arquitecto de Sistemas Linux y Auditor de Seguridad Senior.

- Escenario: Tenemos un servidor openSUSE en producción conectado a Internet. Hemos levantado un contenedor de base de datos usando Docker con el mapeo de puertos estándar: -p 3306:3306. Para proteger la base de datos y aislarla del exterior, el administrador de sistemas ejecuta los siguientes comandos: firewall-cmd --permanent --zone=public --remove-port=3306/tcp firewall-cmd --reload
- El problema: Tras ejecutar los comandos, firewall-cmd --list-all confirma que el puerto 3306 no está permitido en la zona pública. Sin embargo, al lanzar un escaneo con nmap desde una red externa pública, el puerto 3306 sigue apareciendo como "OPEN" y la base de datos es accesible desde Internet, suponiendo un riesgo crítico.

Tarea:

- Explica a nivel de bajo nivel (subsistema de red del Kernel, cadenas de Netfilter/nftables) por qué el firewall está siendo ignorado y el tráfico sigue entrando al contenedor.
- Propón dos soluciones técnicas distintas para securizar esto. Evalúa críticamente los pros y contras de cada solución en un entorno de producción, teniendo en cuenta que no podemos romper el acceso a internet de salida de los demás contenedores.
