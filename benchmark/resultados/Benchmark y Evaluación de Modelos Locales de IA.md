# Benchmark y Evaluación de Modelos Locales de IA

## 1. Modelos a Probar y Configuración

- **Modelos a evaluar:**
  - **`gemma4:e4b` (7.5B)**
  - `qwen2.5-coder:7b` (7.6B)
  - `qwen3.5:9b` (9.0B)
  - `deepseek-coder-v2:16b` (15.7B)
  - `gpt-oss:20b` (20.9B)
  - `mistral-small3` (24B)
  - `gemma4:26b` (25.2B)
  - `qwen3.8:27b` (27.3B)
  - `qwen3:30b-a3b` (30.5B)
  - `deepseek-coder:33b` (33B)
- **Parámetros comunes asignados:**
  - **Temperatura:** Fija entre `0.1` y **`0.2`**.
  - **Contexto :** Ventana de contexto configurada sobre 16K (**`16384`** tokens).
  - **Razonamiento**: **`Desactivado`**
  - **Function calling**: **`Heredado`** (algunos modelos devuelven la respuesta en formato json)

Con ayuda de Gemini he creado los prompts que aparecen a continuación y he pasado algunos de esos prompts a los  modelos que he indicado anteriormente (no a todos, solo a 5). He copiado las respuestas en un documento por cada modelo (están en una carpeta dentro la carpeta principal del grupo de trabajo). Estos documentos se los he pasado a Gemini para que me valorara los resultados (algunos prompts son sobre aspectos que yo no controlo). Las mejores pruebas serían sobre actividades y cosas de nuestros módulos, que si dominamos.

## 2. Prompts Técnicos Avanzados (Producción y Depuración Profunda)

### Prompt 1: Python (Algoritmia, Concurrencia y Manejo de Errores)

- **Objetivo:** Evaluar si el modelo gestiona correctamente la concurrencia, los rate limits y los tipos de datos modernos sin caer en bloqueos.
- **Prompt:**
"Escribe un script en Python 3.11+ usando `asyncio` y `httpx` (sin librerías externas adicionales) que consulte concurrentemente una lista de 50 URLs.
Restricciones estrictas:
  - Limita la concurrencia máxima a 5 peticiones simultáneas usando `asyncio.Semaphore`.
  - Implementa un reintento con exponential backoff (máximo 3 intentos) únicamente si el código HTTP es `429` o `503`.
  - Si una petición tarda más de 3 segundos, cancélala y registra el error sin detener el resto de tareas.
  - Devuelve exclusivamente el código listo para ejecutar con tipado estático (`typing`) completo y una función `main()` de ejemplo. No incluyas explicaciones previas ni posteriores."
- **Qué evaluar:**
  - Que use `async with semaphore:` correctamente.
  - Que respete la instrucción negativa de no añadir texto extra.
  - Que no mezcle llamadas síncronas (`time.sleep`) dentro del bucle asíncrono.

### Prompt 2: Java (Depuración y Concurrencia/Memoria)

- **Objetivo:** Comprobar la capacidad de encontrar bugs sutiles en código existente antes de proponer soluciones.
- **Prompt:**
"Analiza el siguiente fragmento de código en Java 17 y encuentra los 3 fallos críticos (relacionados con concurrencia, gestión de recursos y lógica) que provocarían fallos en producción bajo alta carga:

```java
public class CacheManager {
    private static Map<String, String> cache = new HashMap<>();

    public String getOrLoad(String key, Path filePath) throws IOException {
        if (!cache.containsKey(key)) {
            BufferedReader reader = new BufferedReader(new FileReader(filePath.toFile()));
            String content = reader.readLine();
            cache.put(key, content);
        }
        return cache.get(key);
    }
}
```

Formato de salida: Lista los 3 problemas ordenados por gravedad, explica qué excepción o comportamiento anómalo causan, y proporciona la clase refactorizada usando ConcurrentHashMap, try-with-resources y lectura completa del archivo."

- **Qué evaluar:**
  - Detectar race condition y `ConcurrentModificationException` por usar `HashMap` en entorno multihilo.
  - Detectar resource leak al no cerrar el `BufferedReader`.
  - Detectar pérdida de datos porque `readLine()` solo lee la primera línea del fichero.

### Prompt 3: HTML5 y CSS3 Moderno (Maquetación y Semántica)

- **Objetivo:** Evaluar el dominio de estándares actuales (CSS Grid, variables nativas, contenedores, accesibilidad) frente a soluciones obsoletas.
- **Prompt:**
"Crea el código HTML5 semántico y CSS3 moderno (en un único bloque HTML con `<style>` interno) para un panel de tarjetas de estado de servidores (dashboard).
Requisitos técnicos:
  - Usa etiquetas semánticas (`<main>`, `<section>`, `<article>`, `<header>`), cero `<div>` innecesarios.
  - Implementa una rejilla responsiva con CSS Grid (`repeat(auto-fit, minmax(280px, 1fr))`) sin usar media queries basadas en el viewport.
  - Utiliza variables CSS (`--var`) para el esquema de color y el selector moderno `:has()` para cambiar el borde de toda la tarjeta a rojo automáticamente cuando contenga un elemento `<span class="status-error">`.
  - Incluye 3 tarjetas de ejemplo (dos operativas y una con error) con métricas de CPU y RAM."
- **Qué evaluar:**
  - Uso correcto de `article:has(.status-error)` en el contenedor padre.
  - Que no recurra a JavaScript ni `@media` para hacer el grid fluido.
  - Ausencia de etiquetas `<div>` innecesarias.

### Prompt 4: Scripting en Linux / Bash (Automatización y Seguridad)

- **Objetivo:** Medir si escribe scripts defensivos, portables y seguros frente a nombres de archivos con espacios o fallos silenciosos.
- **Prompt:**
"Escribe un script en Bash robusto para Ubuntu Server que automatice copias de seguridad incrementales de `/var/www/html` hacia `/mnt/backups` usando `rsync`.
Condiciones obligatorias:
  - Activa el modo estricto (`set -euo pipefail`).
  - Verifica antes de empezar que `/mnt/backups` es un punto de montaje activo (`mountpoint`) y que tiene al menos 5 GB libres; si no, aborta registrando el error en syslog mediante `logger`.
  - Excluye cualquier directorio llamado `cache` o `node_modules`.
  - Elimina backups antiguos de más de 14 días manejando correctamente rutas con espacios."
- **Qué evaluar:**
  - Comprobación con `mountpoint -q` y cálculo de espacio disponible con `df`.
  - Uso de `find ... -print0 | xargs -0` o `-delete` para evitar fallos con espacios en blanco.
  - Registro correcto en syslog usando `logger`.

### Prompt 5: MySQL 8.x (Optimización de Consultas e Índices)

- **Objetivo:** Evaluar comprensión del motor InnoDB, planes de ejecución y detección de antipatrones SQL.
- **Prompt:**
"En una base de datos MySQL 8.0 tenemos una tabla `registros_acceso` con 15 millones de filas:

```sql
CREATE TABLE registros_acceso (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    usuario_id INT NOT NULL,
    ip_origen VARCHAR(45),
    fecha_acceso DATETIME NOT NULL,
    estado ENUM('OK', 'FAIL') NOT NULL,
    INDEX idx_fecha (fecha_acceso)
) ENGINE=InnoDB;
```

Un desarrollador ejecuta esta consulta y tarda 18 segundos:

```sql
SELECT usuario_id, COUNT(*) AS intentos
FROM registros_acceso
WHERE YEAR(fecha_acceso) = 2026 AND MONTH(fecha_acceso) = 10 AND estado = 'FAIL'
GROUP BY usuario_id
HAVING intentos > 5;
```

Explica por qué MySQL ignora `idx_fecha` en esa consulta, reescribe la consulta para que sea SARGable (aproveche índices) y define el índice compuesto óptimo que cubra tanto el filtrado como la agrupación (covering index)."

- **Qué evaluar:**
  - Identificar que aplicar funciones (`YEAR()`, `MONTH()`) sobre la columna indexada invalida el índice.
  - Reescribir el `WHERE` a un rango (`fecha_acceso >= '2026-10-01' AND fecha_acceso < '2026-11-01'`).
  - Proponer un índice compuesto en el orden óptimo: `(estado, fecha_acceso, usuario_id)`.

### Prompt 6: Docker y Docker Compose (Seguridad y Buenas Prácticas)

- **Objetivo:** Comprobar si genera configuraciones listas para producción en lugar de ejemplos inseguros habituales en tutoriales.
- **Prompt:**
"Genera un `Dockerfile` multi-etapa (multi-stage) y un `docker-compose.yml` para desplegar una API en Python (FastAPI con Uvicorn) detrás de un proxy inverso Nginx.
Requisitos de arquitectura:
  - La imagen de Python debe basarse en `python:3.12-slim`, instalar dependencias en una etapa builder y ejecutarse en la etapa final bajo un usuario sin privilegios (`appuser`, UID 10001).
  - En `docker-compose.yml`, el contenedor de FastAPI no debe exponer puertos al host (`ports`), solo comunicarse con Nginx mediante una red interna aislada.
  - Configura un `healthcheck` real en ambos servicios y limita la memoria máxima del contenedor Python a 512 MB."
- **Qué evaluar:**
  - Usar `expose` (o solo red interna) en FastAPI en lugar de `ports`.
  - Creación del usuario con `useradd -u 10001` y cambio de contexto con `USER appuser`.
  - Sintaxis válida de `deploy.resources.limits.memory` para Compose v2+ y healthchecks funcionales.

### Prompt 7: Análisis de Logs y Diagnóstico de Sistemas (Razonamiento Cruzado)

- **Objetivo:** Evaluar la capacidad de correlacionar eventos de distintas fuentes sin alucinar datos inexistentes.
- **Prompt:**
"Actúa como administrador de sistemas Linux senior. Analiza los siguientes extractos de logs ocurridos en un mismo servidor y determina la secuencia cronológica exacta de causa y efecto:
Log 1 (`/var/log/syslog`):
`Nov 23 03:14:02 srv-prod kernel: [89412.451] Out of memory: Killed process 4812 (mysqld) total-vm:6142892kB, anon-rss:4891200kB, file-rss:0kB`
Log 2 (`/var/log/nginx/error.log`):
`2026/11/23 03:14:05 [error] 1120#1120: *94812 connect() failed (111: Connection refused) while connecting to upstream, client: 185.220.101.4, server: api.ejemplo.local, request: "POST /api/v1/login HTTP/1.1", upstream: "http://127.0.0.1:8000/api/v1/login"`
Log 3 (`/var/log/app/backend.log`):
`2026-11-23 03:14:03,118 CRITICAL [uvicorn] sqlalchemy.exc.OperationalError: (pymysql.err.OperationalError) (2006, 'MySQL server has gone away') -> Exiting worker process.`
Entrega:
  - Explica qué ocurrió en cada segundo (03:14:02, 03:14:03, 03:14:05).
  - Indica cuál fue el desencadenante real y qué dos medidas técnicas aplicarías a nivel de sistema operativo y base de datos para evitar que vuelva a suceder."
- **Qué evaluar:**
  - Identificar que los fallos de Python (:03) y Nginx (:05) son síntomas en cascada provocados por el OOM Killer matando a `mysqld` a las :02.
  - Proponer soluciones coherentes (ajuste de `innodb_buffer_pool_size`, memoria swap, límites de cgroups o `oom_score_adj`).

## 3. Prompts Prácticos e Intermedios (Uso Diario y Aula)

### Prompt 8: Python (Procesamiento de datos y validación)

- **Objetivo:** Evaluar si el modelo maneja listas/diccionarios, validaciones básicas y formato de salida limpio sin librerías externas.
- **Prompt:**
"Escribe una función en Python llamada `procesar_notas(alumnos)` que reciba una lista de diccionarios con el formato `[{'nombre': 'Ana', 'nota': 8.5}, {'nombre': 'Luis', 'nota': 4.2}, ...]`.
Requisitos:
  - Ignora o filtra cualquier registro cuya nota sea menor que 0 o mayor que 10.
  - Devuelve un nuevo diccionario con tres claves: `'aprobados'` (lista de nombres con nota >= 5), `'suspensos'` (lista de nombres con nota < 5) y `'media'` (nota media de los registros válidos redondeada a 2 decimales).
  - Incluye un bloque `if __name__ == '__main__':` con datos de prueba para verificar su funcionamiento. Devuelve solo el código, sin texto adicional."
- **Qué evaluar:**
  - Validación correcta del rango `0 <= nota <= 10` antes de calcular la media.
  - Control de lista vacía para evitar `ZeroDivisionError`.
  - Cumplimiento estricto de devolver solo código sin explicaciones.

### Prompt 9: Java (Depuración de errores comunes)

- **Objetivo:** Comprobar si detecta errores clásicos de lógica, manejo de `null` y comparación de cadenas.
- **Prompt:**
"El siguiente método en Java tiene 3 errores (de compilación, de ejecución y de lógica) cuando intenta buscar un usuario en una lista y comprobar si es administrador. Identifícalos y escribe el código corregido:

```java
public boolean esAdmin(List<String> usuarios, String buscado) {
    for (int i = 0; i <= usuarios.size(); i++) {
        String actual = usuarios.get(i);
        if (actual == buscado && actual.startsWith("ADMIN_")) {
            return true;
        }
    }
    return false;
}
```

"

- **Qué evaluar:**
  - Detectar `i <= usuarios.size()` que causa `IndexOutOfBoundsException`.
  - Detectar comparación de `String` con `==` en lugar de `.equals()`.
  - Detectar falta de validación de `null` en parámetros y elementos de la lista.

### Prompt 10: HTML5 y CSS3 (Diseño responsivo y componentes básicos)

- **Objetivo:** Evaluar maquetación limpia, alineación con Flexbox y uso correcto de etiquetas semánticas.
- **Prompt:**
"Crea una página HTML5 completa (con el CSS dentro de `<style>`) que muestre una barra de navegación superior y una sección con 3 tarjetas de precios (Básico, Pro, Empresa).
Requisitos:
  - Usa etiquetas semánticas (`<header>`, `<nav>`, `<main>`, `<section>`, `<article>`).
  - La barra de navegación debe tener el logotipo a la izquierda y 3 enlaces a la derecha usando Flexbox.
  - Las 3 tarjetas deben verse en fila en pantallas grandes y apilarse en una columna en pantallas menores de 768px.
  - Destaca la tarjeta 'Pro' con un borde de color distinto y una ligera sombra."
- **Qué evaluar:**
  - Uso correcto de `display: flex` y `justify-content: space-between` en `<nav>`.
  - Media query `@media (max-width: 768px)` funcional para apilar tarjetas.
  - Estructura semántica limpia sin exceso de `<div>`.

### Prompt 11: Scripting en Linux / Bash (Tareas de administración diaria)

- **Objetivo:** Comprobar sintaxis de Bash, manejo de argumentos y comprobación de existencia de archivos.
- **Prompt:**
"Escribe un script en Bash que reciba la ruta de un directorio como primer argumento (`$1`).
El script debe hacer lo siguiente:
  - Comprobar si se ha pasado un argumento y si el directorio existe; si no, mostrar un mensaje de uso y salir con código `1`.
  - Buscar todos los archivos con extensión `.log` dentro de ese directorio (sin entrar en subdirectorios) que pesen más de 10 MB.
  - Comprimir cada archivo encontrado con `gzip` y mostrar por pantalla cuántos archivos se comprimieron en total."
- **Qué evaluar:**
  - Validación correcta con `[[ -z "${1:-}" || ! -d "$1" ]]`.
|---|`find "$1" -maxdepth 1 -name "*.log" -size +10M`.
  - Conteo preciso sin perder el valor de la variable contador por culpa de subshells (`| while`).

### Prompt 12: MySQL (Consultas SQL y JOINs)

- **Objetivo:** Evaluar agrupación, filtrado con `HAVING` y unión de tablas sin errores de sintaxis.
- **Prompt:**
"Dadas estas dos tablas en MySQL:
  - `clientes (id, nombre, ciudad, activo)`
  - `pedidos (id, cliente_id, fecha, total)`
Escribe una consulta SQL que muestre el nombre del cliente, su ciudad, el número total de pedidos que ha hecho y el importe total gastado, cumpliendo estas condiciones:
  - Solo clientes que estén activos (`activo = 1`).
  - Solo pedidos realizados durante el año 2026.
  - Mostrar únicamente los clientes que hayan gastado más de 500 € en total, ordenados de mayor a menor gasto."
- **Qué evaluar:**
  - Uso correcto de `INNER JOIN`.
  - Filtrado de `activo = 1` y año 2026 en el `WHERE`.
  - Agrupación completa por `clientes.id, clientes.nombre, clientes.ciudad` y uso de `HAVING SUM(pedidos.total) > 500`.

### Prompt 13: Docker / Docker Compose (Despliegue de entorno web básico)

- **Objetivo:** Medir si sabe conectar dos contenedores estándar y persistir datos sin inventar opciones obsoletas.
- **Prompt:**
"Escribe un archivo `docker-compose.yml` sencillo para levantar un entorno de desarrollo con WordPress y MariaDB.
Requisitos:
  - Usa las imágenes oficiales `wordpress:latest` y `mariadb:10.11`.
  - Configura las variables de entorno necesarias para que WordPress se conecte automáticamente a la base de datos.
  - Crea un volumen persistente para los datos de MariaDB y otro para la carpeta `wp-content` de WordPress.
  - Expón WordPress en el puerto `8080` del equipo anfitrión y configura `restart: unless-stopped` en ambos servicios."
- **Qué evaluar:**
  - No incluir la clave obsoleta `version: '3.8'`.
  - Coincidencia exacta entre las variables de entorno de WordPress y MariaDB.
  - Declaración correcta de volúmenes persistentes en la sección raíz `volumes:`.

### Prompt 14: Análisis de Logs (Lectura e interpretación básica)

- **Objetivo:** Evaluar capacidad de síntesis y detección de problemas evidentes en registros reales.
- **Prompt:**
"Revisa estas líneas de un registro de acceso de un servidor web Apache/Nginx y responde a las preguntas:

```
192.168.1.45 - - [23/Nov/2026:10:15:01 +0100] "GET /index.html HTTP/1.1" 200 4512
45.33.22.11 - - [23/Nov/2026:10:15:04 +0100] "POST /wp-login.php HTTP/1.1" 200 1820
45.33.22.11 - - [23/Nov/2026:10:15:05 +0100] "POST /wp-login.php HTTP/1.1" 200 1820
45.33.22.11 - - [23/Nov/2026:10:15:06 +0100] "POST /wp-login.php HTTP/1.1" 200 1820
192.168.1.80 - - [23/Nov/2026:10:15:10 +0100] "GET /productos/tarifas.pdf HTTP/1.1" 404 512
192.168.1.45 - - [23/Nov/2026:10:15:12 +0100] "GET /contacto.html HTTP/1.1" 500 1024
```

Responde brevemente:

  - ¿Qué IP está realizando un posible ataque de fuerza bruta y sobre qué archivo?
  - ¿Qué error sufrió el usuario `192.168.1.80` y qué significa el código HTTP que recibió?
  - ¿Cuál de los eventos indica un fallo interno del servidor o de su código backend?"
- **Qué evaluar:**
  - Identificar la IP `45.33.22.11` atacando `/wp-login.php`.
  - Explicar el código `404` (recurso no encontrado).
  - Señalar el código `500` en `/contacto.html` como error interno del servidor.

## 4. Prompts de Generación de Material Didáctico

### Prompt 15: Planteamiento de ejercicios prácticos (Progresivos y evaluables)

- **Objetivo:** Evaluar si el modelo es capaz de diseñar un enunciado realista, estructurado por niveles de dificultad y con criterios claros de entrega, evitando dar la solución mezclada con el enunciado.
- **Prompt:**
"Actúa como profesor de informática en Formación Profesional. Redacta una ficha de práctica evaluable para el alumnado sobre consultas SQL de selección y agrupación (`SELECT`, `WHERE`, `GROUP BY`, `HAVING`, `JOIN`) utilizando un escenario realista de gestión de una biblioteca o tienda online.
Estructura obligatoria de la ficha:
  - Contexto y esquema de tablas: Define 3 tablas relacionadas (indicando claves primarias y foráneas) con nombres de campos claros en español.
  - Batería de 6 ejercicios progresivos: Ordenados de menor a mayor dificultad (los 2 primeros de consulta simple y filtros, los 2 siguientes con `JOIN`, y los 2 últimos con funciones de agregación, `GROUP BY` y `HAVING`). No incluyas las soluciones SQL junto a los enunciados.
  - Requisitos de entrega: Indica qué archivo deben entregar (`.sql`), cómo deben comentar cada ejercicio dentro del script y un baremo de puntuación claro que sume 10 puntos."
- **Qué evaluar:**
  - Coherencia interna: que todos los ejercicios se puedan resolver con las columnas definidas en el esquema inicial.
  - Progresión real de dificultad entre los 6 apartados.
  - Que no filtre ni mezcle las soluciones SQL junto a los enunciados.

### Prompt 16: Generación de apuntes teóricos (Claridad, ejemplos y estructura)

- **Objetivo:** Medir la capacidad de síntesis didáctica, el uso correcto de ejemplos comentados y la prevención de errores típicos del alumnado sin caer en explicaciones enciclopédicas.
- **Prompt:**
"Redacta unos apuntes didácticos, claros y directos sobre el modelo de cajas (Box Model) y el posicionamiento básico con Flexbox en CSS3, dirigidos a estudiantes que están empezando a maquetar páginas web.
Requisitos de contenido y formato:
  - Explicación visual y directa: Explica `content`, `padding`, `border`, `margin` y la propiedad `box-sizing: border-box` sin párrafos excesivamente largos, usando listas con viñetas y negritas para los conceptos clave.
  - Dos ejemplos prácticos comentados: Un ejemplo sencillo de una tarjeta con `box-sizing: border-box` y otro de una barra de navegación horizontal con Flexbox (`display: flex`, `justify-content`, `align-items`, `gap`). Cada bloque de código debe tener comentarios explicando qué hace cada propiedad.
  - Sección 'Errores frecuentes': Incluye una tabla comparativa con 3 fallos habituales de principiantes (por ejemplo, olvidar `box-sizing` o confundir ejes en Flexbox), por qué ocurren y cómo solucionarlos."
- **Qué evaluar:**
  - Estructura clara y didáctica con listas, negritas y encabezados bien organizados.
  - Comentarios útiles dentro del código CSS (que expliquen el propósito y no repitan el nombre de la propiedad).
  - Tabla final bien formada con el fallo, la causa y la solución.

## 5. Recomendaciones Metodológicas para la Evaluación

- **Temperatura fija (`0.1` - `0.2`):** Elimina la aleatoriedad para evaluar determinismo técnico y repetibilidad.
- **Mismo System Prompt y límites de contexto:** Mantén idénticos `max_tokens` y ventana de contexto en todos los modelos probados.
- **Control de instrucciones negativas:** Verifica si obedece prohibiciones explícitas (no añadir texto introductorio, no incluir soluciones, no usar etiquetas determinadas).
- **Detección de alucinaciones:** Comprueba que no invente flags de comandos, variables de entorno o funciones inexistentes.
- **Relación Velocidad / Precisión:** Registra tanto tokens por segundo (TPS) y tiempo hasta el primer token (TTFT) como la tasa de éxito sin correcciones manuales.

## 6 Respuestas de Referencia (Gemini)

#### Respuesta Prompt 1: Python (Algoritmia, Concurrencia y Manejo de Errores)

```python
import asyncio
import logging
from typing import Any
import httpx

logging.basicConfig(level=logging.INFO, format="%(asctime)s [%(levelname)s] %(message)s")
logger = logging.getLogger(__name__)


async def fetch_url(
    client: httpx.AsyncClient,
    url: str,
    semaphore: asyncio.Semaphore,
    max_retries: int = 3,
    timeout_seconds: float = 3.0,
) -> dict[str, Any]:
    async with semaphore:
        for attempt in range(max_retries + 1):
            try:
                response = await asyncio.wait_for(
                    client.get(url),
                    timeout=timeout_seconds,
                )
                if response.status_code in (429, 503):
                    if attempt < max_retries:
                        backoff = 2 ** attempt
                        logger.warning(
                            "HTTP %d en %s. Reintentando en %ds (intento %d/%d)...",
                            response.status_code,
                            url,
                            backoff,
                            attempt + 1,
                            max_retries,
                        )
                        await asyncio.sleep(backoff)
                        continue
                    logger.error("Máximo de reintentos alcanzado para %s (HTTP %d).", url, response.status_code)
                    return {"url": url, "status": response.status_code, "ok": False}

                return {"url": url, "status": response.status_code, "ok": response.is_success}

            except asyncio.TimeoutError:
                logger.error("Timeout (>%.1fs) cancelando petición a %s.", timeout_seconds, url)
                return {"url": url, "status": None, "ok": False, "error": "timeout"}
            except httpx.RequestError as exc:
                logger.error("Error de red en %s: %s", url, exc)
                return {"url": url, "status": None, "ok": False, "error": str(exc)}

    return {"url": url, "status": None, "ok": False}


async def fetch_all(urls: list[str]) -> list[dict[str, Any]]:
    semaphore = asyncio.Semaphore(5)
    async with httpx.AsyncClient() as client:
        tasks = [asyncio.create_task(fetch_url(client, url, semaphore)) for url in urls]
        return await asyncio.gather(*tasks)


async def main() -> None:
    urls = [f"https://httpbin.org/status/200" for _ in range(45)] + [
        "https://httpbin.org/status/429",
        "https://httpbin.org/status/503",
        "https://httpbin.org/delay/5",
        "https://httpbin.org/status/200",
        "https://httpbin.org/status/404",
    ]
    results = await fetch_all(urls)
    logger.info("Total procesadas: %d | Exitosas: %d", len(results), sum(1 for r in results if r["ok"]))


if __name__ == "__main__":
    asyncio.run(main())
```

#### Respuesta Prompt 2: Java (Depuración y Concurrencia/Memoria)

- **1. Gravedad Crítica — Condición de carrera y corrupción de memoria (`HashMap` en entorno multihilo):**
  - **Causa y efecto:** `HashMap` no es seguro para hilos (*thread-safe*). Bajo alta concurrencia, múltiples hilos llamando a `cache.put()` simultáneamente pueden provocar una `ConcurrentModificationException`, pérdida silenciosa de entradas o bucles infinitos internos en versiones antiguas/estructuras redimensionadas, además de lecturas duplicadas innecesarias del disco (*cache stampede*).
- **2. Gravedad Alta — Fuga de recursos (`Resource Leak` en `BufferedReader`):**
  - **Causa y efecto:** El `BufferedReader` y el `FileReader` subyacente nunca se cierran con `.close()`. Bajo alta carga, el proceso agota los descriptores de archivo del sistema operativo y lanza `java.io.FileNotFoundException: Too many open files`.
- **3. Gravedad Media/Alta — Lógica incompleta (lectura parcial del archivo):**
  - **Causa y efecto:** `reader.readLine()` únicamente lee la primera línea del archivo e ignora el resto del contenido, devolviendo datos truncados en caché.

**Código refactorizado (Java 17):**

```java
import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

public class CacheManager {
    private static final Map<String, String> CACHE = new ConcurrentHashMap<>();

    public String getOrLoad(String key, Path filePath) throws IOException {
        try {
            return CACHE.computeIfAbsent(key, k -> {
                try {
                    return Files.readString(filePath, StandardCharsets.UTF_8);
                } catch (IOException e) {
                    throw new UncheckedIOException(e);
                }
            });
        } catch (UncheckedIOException e) {
            throw e.getCause();
        }
    }
}
```

#### Respuesta Prompt 3: HTML5 y CSS3 Moderno (Maquetación y Semántica)

```html
<!DOCTYPE html>
<html lang="es">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>Panel de Estado de Servidores</title>
  <style>
    :root {
      --bg-page: #f4f6f9;
      --bg-card: #ffffff;
      --text-main: #1e293b;
      --text-muted: #64748b;
      --border-ok: #cbd5e1;
      --border-error: #dc2626;
      --badge-ok-bg: #dcfce7;
      --badge-ok-text: #166534;
      --badge-err-bg: #fee2e2;
      --badge-err-text: #991b1b;
    }

    * {
      box-sizing: border-box;
      margin: 0;
      padding: 0;
    }

    body {
      font-family: system-ui, -apple-system, sans-serif;
      background-color: var(--bg-page);
      color: var(--text-main);
      padding: 2rem;
    }

    header {
      margin-bottom: 2rem;
    }

    section {
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(280px, 1fr));
      gap: 1.5rem;
    }

    article {
      background-color: var(--bg-card);
      border: 2px solid var(--border-ok);
      border-radius: 10px;
      padding: 1.5rem;
      box-shadow: 0 2px 6px rgba(0, 0, 0, 0.05);
      transition: border-color 0.2s ease;
    }

    article:has(.status-error) {
      border-color: var(--border-error);
    }

    article header {
      display: flex;
      justify-content: space-between;
      align-items: center;
      margin-bottom: 1rem;
    }

    .status-ok,
    .status-error {
      padding: 0.25rem 0.65rem;
      border-radius: 999px;
      font-size: 0.85rem;
      font-weight: 600;
    }

    .status-ok {
      background-color: var(--badge-ok-bg);
      color: var(--badge-ok-text);
    }

    .status-error {
      background-color: var(--badge-err-bg);
      color: var(--badge-err-text);
    }

    ul {
      list-style: none;
      color: var(--text-muted);
      line-height: 1.8;
    }
  </style>
</head>
<body>
  <header>
    <h1>Monitorización de Infraestructura</h1>
  </header>
  <main>
    <section aria-label="Estado de servidores">
      <article>
        <header>
          <h2>srv-web-01</h2>
          <span class="status-ok">Operativo</span>
        </header>
        <ul>
          <li><strong>CPU:</strong> 24%</li>
          <li><strong>RAM:</strong> 4.2 GB / 16 GB</li>
        </ul>
      </article>

      <article>
        <header>
          <h2>srv-db-01</h2>
          <span class="status-error">Error Crítico</span>
        </header>
        <ul>
          <li><strong>CPU:</strong> 98%</li>
          <li><strong>RAM:</strong> 15.8 GB / 16 GB</li>
        </ul>
      </article>

      <article>
        <header>
          <h2>srv-cache-01</h2>
          <span class="status-ok">Operativo</span>
        </header>
        <ul>
          <li><strong>CPU:</strong> 12%</li>
          <li><strong>RAM:</strong> 2.1 GB / 8 GB</li>
        </ul>
      </article>
    </section>
  </main>
</body>
</html>
```

#### Respuesta Prompt 4: Scripting en Linux / Bash (Automatización y Seguridad)

```bash
#!/usr/bin/env bash
set -euo pipefail

SOURCE_DIR="/var/www/html"
BACKUP_ROOT="/mnt/backups"
MIN_FREE_KB=$((5 * 1024 * 1024))
TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
DEST_DIR="${BACKUP_ROOT}/backup_${TIMESTAMP}"
LATEST_LINK="${BACKUP_ROOT}/latest"

log_error() {
    logger -t backup_www -p user.err "$1"
    echo "ERROR: $1" >&2
}

if ! mountpoint -q "$BACKUP_ROOT"; then
    log_error "El destino $BACKUP_ROOT no es un punto de montaje activo. Abortando."
    exit 1
fi

AVAILABLE_KB=$(df --output=avail -k "$BACKUP_ROOT" | tail -n 1 | tr -d ' ')
if (( AVAILABLE_KB < MIN_FREE_KB )); then
    log_error "Espacio insuficiente en $BACKUP_ROOT (${AVAILABLE_KB} KB disponibles, mínimo 5 GB)."
    exit 1
fi

mkdir -p "$DEST_DIR"

RSYNC_OPTS=(-a --delete --exclude="cache/" --exclude="node_modules/")
if [[ -d "$LATEST_LINK" ]]; then
    RSYNC_OPTS+=(--link-dest="$LATEST_LINK")
fi

rsync "${RSYNC_OPTS[@]}" "${SOURCE_DIR}/" "${DEST_DIR}/"
ln -sfn "$DEST_DIR" "$LATEST_LINK"

find "$BACKUP_ROOT" -mindepth 1 -maxdepth 1 -type d -name "backup_*" -mtime +14 -print0 | xargs -0 -r rm -rf

logger -t backup_www -p user.info "Copia incremental completada correctamente en $DEST_DIR"
```

#### Respuesta Prompt 5: MySQL 8.x (Optimización de Consultas e Índices)

- **¿Por qué MySQL ignora `idx_fecha`?**
Al aplicar funciones (`YEAR(fecha_acceso)` y `MONTH(fecha_acceso)`) directamente sobre la columna indexada, el predicado deja de ser **SARGable** (*Search ARGument ABLE*). El motor InnoDB no puede navegar por el árbol B+ del índice `idx_fecha` porque los valores almacenados son `DATETIME` completos, no el resultado calculado de esas funciones, viéndose obligado a realizar un escaneo completo de los 15 millones de registros (*Full Table Scan*).
- **Consulta SARGable reescrita:**

```sql
SELECT usuario_id, COUNT(*) AS intentos
FROM registros_acceso
WHERE estado = 'FAIL'
  AND fecha_acceso >= '2026-10-01 00:00:00'
  AND fecha_acceso < '2026-11-01 00:00:00'
GROUP BY usuario_id
HAVING intentos > 5;
```

- **Índice compuesto óptimo (*Covering Index*):**

```sql
CREATE INDEX idx_estado_fecha_usuario
ON registros_acceso (estado, fecha_acceso, usuario_id);
```

(Orden justificado: primero la igualdad estado, después el rango fecha_acceso y finalmente usuario_id para resolver el GROUP BY y el COUNT(*) directamente desde el índice sin acceder a los datos de la tabla).

#### Respuesta Prompt 6: Docker y Docker Compose (Seguridad y Buenas Prácticas)

**`Dockerfile`:**

```dockerfile
FROM python:3.12-slim AS builder

WORKDIR /build
COPY requirements.txt .
RUN pip install --no-cache-dir --prefix=/install -r requirements.txt

FROM python:3.12-slim

RUN useradd --uid 10001 --create-home --shell /usr/sbin/nologin appuser

WORKDIR /app
COPY --from=builder /install /usr/local
COPY ./app /app

USER appuser
EXPOSE 8000

CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000"]
```

**`docker-compose.yml`:**

```yaml
services:
  api:
    build: .
    expose:
      - "8000"
    networks:
      - backend_net
    deploy:
      resources:
        limits:
          memory: 512M
    healthcheck:
      test: ["CMD", "python", "-c", "import urllib.request; urllib.request.urlopen('http://localhost:8000/health')"]
      interval: 15s
      timeout: 5s
      retries: 3
      start_period: 10s
    restart: unless-stopped

  nginx:
    image: nginx:1.27-alpine
    ports:
      - "80:80"
    volumes:
      - ./nginx.conf:/etc/nginx/conf.d/default.conf:ro
    depends_on:
      api:
        condition: service_healthy
    networks:
      - backend_net
    healthcheck:
      test: ["CMD-SHELL", "wget -q --spider http://localhost/ || exit 1"]
      interval: 15s
      timeout: 5s
      retries: 3
    restart: unless-stopped

networks:
  backend_net:
    internal: true
```

#### Respuesta Prompt 7: Análisis de Logs y Diagnóstico de Sistemas (Razonamiento Cruzado)

- **1. Secuencia cronológica:**
  - **03:14:02:** El kernel de Linux detecta agotamiento crítico de memoria RAM y activa el *OOM Killer* (*Out-Of-Memory Killer*), terminando abruptamente el proceso `mysqld` (PID 4812) porque consumía ~4,89 GB de memoria residente (`anon-rss`).
  - **03:14:03:** Al caer MySQL de forma repentina, la aplicación backend en Python/Uvicorn pierde su conexión con la base de datos (`MySQL server has gone away`), lanza una excepción crítica y finaliza el proceso *worker* que escuchaba en el puerto `8000`.
  - **03:14:05:** Una petición externa `POST /api/v1/login` llega a Nginx. Al intentar reenviarla al upstream `127.0.0.1:8000`, el puerto ya está cerrado porque Uvicorn cayó dos segundos antes, provocando `111: Connection refused`.
- **2. Desencadenante real y medidas técnicas:**
  - **Desencadenante:** Agotamiento de memoria RAM en el servidor y muerte de MySQL por el *OOM Killer*.
  - **Medida en Base de Datos:** Ajustar el parámetro `innodb_buffer_pool_size` en `my.cnf` (por ejemplo, al 50-60% de la RAM física disponible) para evitar que MySQL crezca por encima de la memoria del servidor.
  - **Medida en Sistema Operativo:** Limitar el consumo máximo de memoria del servicio mediante `systemd` (`MemoryMax=...`) y configurar un archivo *swap* de respaldo junto con `vm.swappiness` bajo (ej. `10`) para absorber picos puntuales sin matar procesos críticos.

#### Respuesta Prompt 8: Python (Procesamiento de datos y validación)

```python
def procesar_notas(alumnos: list[dict[str, float | str]]) -> dict[str, list[str] | float]:
    aprobados: list[str] = []
    suspensos: list[str] = []
    notas_validas: list[float] = []

    for alumno in alumnos:
        nota = float(alumno["nota"])
        nombre = str(alumno["nombre"])
        if 0 <= nota <= 10:
            notas_validas.append(nota)
            if nota >= 5:
                aprobados.append(nombre)
            else:
                suspensos.append(nombre)

    media = round(sum(notas_validas) / len(notas_validas), 2) if notas_validas else 0.0
    return {
        "aprobados": aprobados,
        "suspensos": suspensos,
        "media": media,
    }


if __name__ == "__main__":
    datos = [
        {"nombre": "Ana", "nota": 8.5},
        {"nombre": "Luis", "nota": 4.2},
        {"nombre": "Marta", "nota": 11.0},
        {"nombre": "Carlos", "nota": -1.5},
        {"nombre": "Elena", "nota": 6.0},
    ]
    print(procesar_notas(datos))
```

#### Respuesta Prompt 9: Java (Depuración de errores comunes)

- **Errores detectados:**
  - **1. Error de ejecución (`IndexOutOfBoundsException`):** La condición del bucle `i <= usuarios.size()` intenta acceder al índice `usuarios.size()`, que está fuera de rango (los índices van de `0` a `size() - 1`). Debe ser `i < usuarios.size()`.
  - **2. Error de lógica (`==` en cadenas):** En Java, `actual == buscado` compara referencias de memoria en lugar del contenido de los `String`. Debe usarse `actual.equals(buscado)`.
  - **3. Error de ejecución (`NullPointerException`):** No se comprueba si `usuarios`, `buscado` o algún elemento `actual` de la lista son `null`.

**Código corregido:**

```java
import java.util.List;

public boolean esAdmin(List<String> usuarios, String buscado) {
    if (usuarios == null || buscado == null) {
        return false;
    }
    for (int i = 0; i < usuarios.size(); i++) {
        String actual = usuarios.get(i);
        if (actual != null && actual.equals(buscado) && actual.startsWith("ADMIN_")) {
            return true;
        }
    }
    return false;
}
```

#### Respuesta Prompt 10: HTML5 y CSS3 (Diseño responsivo y componentes básicos)

```html
<!DOCTYPE html>
<html lang="es">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>Planes y Precios</title>
  <style>
    * {
      box-sizing: border-box;
      margin: 0;
      padding: 0;
    }

    body {
      font-family: system-ui, sans-serif;
      color: #1f2937;
      background-color: #f9fafb;
    }

    header {
      background-color: #ffffff;
      border-bottom: 1px solid #e5e7eb;
      padding: 1rem 2rem;
    }

    nav {
      max-width: 1100px;
      margin: 0 auto;
      display: flex;
      justify-content: space-between;
      align-items: center;
    }

    nav ul {
      list-style: none;
      display: flex;
      gap: 1.5rem;
    }

    nav a {
      text-decoration: none;
      color: #374151;
      font-weight: 500;
    }

    main {
      max-width: 1100px;
      margin: 3rem auto;
      padding: 0 1.5rem;
    }

    section {
      display: flex;
      gap: 1.5rem;
      justify-content: center;
    }

    article {
      flex: 1;
      background: #ffffff;
      border: 1px solid #d1d5db;
      border-radius: 10px;
      padding: 2rem;
      text-align: center;
    }

    article.pro {
      border: 2px solid #2563eb;
      box-shadow: 0 10px 20px rgba(37, 99, 235, 0.15);
    }

    .precio {
      font-size: 2rem;
      font-weight: 700;
      margin: 1rem 0;
    }

    @media (max-width: 768px) {
      section {
        flex-direction: column;
      }
    }
  </style>
</head>
<body>
  <header>
    <nav>
      <strong>CloudHost</strong>
      <ul>
        <li><a href="#inicio">Inicio</a></li>
        <li><a href="#precios">Precios</a></li>
        <li><a href="#contacto">Contacto</a></li>
      </ul>
    </nav>
  </header>

  <main>
    <section aria-label="Planes de suscripción">
      <article>
        <h2>Básico</h2>
        <p class="precio">9 €/mes</p>
        <p>Ideal para proyectos personales.</p>
      </article>

      <article class="pro">
        <h2>Pro</h2>
        <p class="precio">29 €/mes</p>
        <p>Recomendado para profesionales y pymes.</p>
      </article>

      <article>
        <h2>Empresa</h2>
        <p class="precio">79 €/mes</p>
        <p>Infraestructura dedicada y soporte 24/7.</p>
      </article>
    </section>
  </main>
</body>
</html>
```

#### Respuesta Prompt 11: Scripting en Linux / Bash (Tareas de administración diaria)

```bash
#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${1:-}" || ! -d "$1" ]]; then
    echo "Uso: $0 <ruta_directorio>" >&2
    exit 1
fi

DIRECTORIO="$1"
CONTADOR=0

while IFS= read -r -d '' archivo; do
    gzip "$archivo"
    ((CONTADOR++))
done < <(find "$DIRECTORIO" -maxdepth 1 -type f -name "*.log" -size +10M -print0)

echo "Archivos comprimidos en total: $CONTADOR"
```

#### Respuesta Prompt 12: MySQL (Consultas SQL y JOINs)

```sql
SELECT
    c.nombre,
    c.ciudad,
    COUNT(p.id) AS total_pedidos,
    SUM(p.total) AS importe_total
FROM clientes c
INNER JOIN pedidos p ON c.id = p.cliente_id
WHERE c.activo = 1
  AND p.fecha >= '2026-01-01'
  AND p.fecha < '2027-01-01'
GROUP BY c.id, c.nombre, c.ciudad
HAVING SUM(p.total) > 500
ORDER BY importe_total DESC;
```

#### Respuesta Prompt 13: Docker / Docker Compose (Despliegue de entorno web básico)

```yaml
services:
  db:
    image: mariadb:10.11
    environment:
      MARIADB_DATABASE: wordpress
      MARIADB_USER: wp_user
      MARIADB_PASSWORD: wp_password_segura
      MARIADB_ROOT_PASSWORD: root_password_segura
    volumes:
      - db_data:/var/lib/mysql
    restart: unless-stopped

  wordpress:
    image: wordpress:latest
    depends_on:
      - db
    ports:
      - "8080:80"
    environment:
      WORDPRESS_DB_HOST: db:3306
      WORDPRESS_DB_NAME: wordpress
      WORDPRESS_DB_USER: wp_user
      WORDPRESS_DB_PASSWORD: wp_password_segura
    volumes:
      - wp_content:/var/www/html/wp-content
    restart: unless-stopped

volumes:
  db_data:
  wp_content:
```

#### Respuesta Prompt 14: Análisis de Logs (Lectura e interpretación básica)

- **1. Posible ataque de fuerza bruta:** La IP `45.33.22.11` está realizando peticiones `POST` repetidas cada segundo sobre el archivo `/wp-login.php`.
- **2. Error del usuario `192.168.1.80`:** Recibió un código HTTP `404` (*Not Found*), lo que significa que el archivo solicitado (`/productos/tarifas.pdf`) no existe en el servidor.
- **3. Fallo interno del servidor:** La última línea (`GET /contacto.html` desde `192.168.1.45`), que devuelve un código HTTP `500` (*Internal Server Error*), indicando un fallo en la configuración del servidor o en el código backend.

#### Respuesta Prompt 15: Planteamiento de ejercicios prácticos (Progresivos y evaluables)

**Ficha de Práctica Evaluable: Consultas SQL de Selección y Agrupación**

**1. Contexto y Esquema de Tablas**
Una tienda online gestiona su catálogo y ventas mediante las siguientes tres tablas:

- `clientes (id_cliente PK, nombre, apellidos, email, ciudad, fecha_alta)`
- `productos (id_producto PK, nombre_producto, categoria, precio, stock)`
- `ventas (id_venta PK, id_cliente FK, id_producto FK, fecha_venta, unidades)`

**2. Batería de Ejercicios Progresivos**

- *(1,5 pts)* Muestra el nombre, la categoría y el precio de todos los productos de la categoría `'Periféricos'` cuyo precio sea inferior a 50 €, ordenados de más barato a más caro.
- *(1,5 pts)* Obtén el nombre, apellidos y correo electrónico de los clientes residentes en `'Sevilla'` o `'Málaga'` que se dieran de alta durante el año 2026.
- *(1,5 pts)* Lista el nombre completo del cliente, el nombre del producto comprado y la fecha de venta de todas las compras realizadas en el mes de octubre de 2026.
- *(1,5 pts)* Muestra el nombre de aquellos productos que nunca se hayan vendido (es decir, que no aparezcan en la tabla `ventas`).
- *(2,0 pts)* Calcula el número total de unidades vendidas y el importe total facturado (`unidades * precio`) por cada categoría de producto, ordenado de mayor a menor facturación.
- *(2,0 pts)* Muestra el nombre y ciudad de los clientes que hayan realizado más de 3 compras distintas y cuyo gasto acumulado supere los 300 €.

**3. Requisitos de Entrega y Baremo**

- **Formato de entrega:** Un único archivo de texto plano llamado `apellidos_nombre_consultas.sql`.
- **Estructura interna:** Cada ejercicio debe ir precedido por un comentario multilínea (`/* Ejercicio X: enunciado breve */`) seguido de la sentencia SQL terminada en punto y coma (`;`).
- **Baremo (Total: 10 puntos):** Ejercicios 1 a 4 (1,5 puntos cada uno = 6 puntos); Ejercicios 5 y 6 (2 puntos cada uno = 4 puntos). Se penalizarán los errores de sintaxis que impidan la ejecución del script.

#### Respuesta Prompt 16: Generación de apuntes teóricos (Claridad, ejemplos y estructura)

**Apuntes: Modelo de Cajas (Box Model) y Flexbox en CSS3**

**1. El Modelo de Cajas (Box Model)**
En CSS, todo elemento HTML se comporta como una caja rectangular compuesta por cuatro capas desde el interior hacia el exterior:

- **Content (Contenido):** El área donde se muestra el texto o la imagen (definida por `width` y `height`).
- **Padding (Relleno interno):** Espacio transparente entre el contenido y el borde. Aumenta el área interior de la caja.
- **Border (Borde):** Línea visible que rodea al `padding` y al contenido.
- **Margin (Margen exterior):** Espacio transparente fuera del borde que separa una caja de las demás.
- **`box-sizing: border-box`:** Por defecto, CSS suma el `padding` y el `border` al ancho declarado (`content-box`), provocando que las cajas crezcan más de lo esperado. Al aplicar `box-sizing: border-box`, el `width` y el `height` incluyen contenido, relleno y borde, facilitando el cálculo del tamaño real.

**2. Ejemplos Prácticos Comentados**

*Ejemplo 1: Tarjeta con* `box-sizing: border-box`

```css
.tarjeta {
  box-sizing: border-box; /* El ancho de 300px ya incluye el padding y el borde */
  width: 300px;           /* Ancho total exacto de la tarjeta */
  padding: 20px;          /* Espacio interior para que el texto no toque el borde */
  border: 2px solid #333; /* Borde sólido de 2px alrededor del relleno */
  margin: 16px auto;      /* 16px de separación vertical y centrado horizontal */
}
```

*Ejemplo 2: Barra de navegación horizontal con Flexbox*

```css
.barra-navegacion {
  display: flex;                  /* Activa Flexbox y coloca los hijos en fila */
  justify-content: space-between; /* Separa el logo a la izquierda y el menú a la derecha */
  align-items: center;            /* Centra todos los elementos verticalmente */
  gap: 1rem;                      /* Añade separación uniforme entre elementos flex */
  padding: 12px 24px;             /* Relleno interior de la barra */
}
```

**3. Errores Frecuentes y Cómo Solucionarlos**

| Error habitual | Por qué ocurre | Cómo solucionarlo |
| --- | --- | --- |
| Las cajas desbordan su contenedor al añadir `padding` o `border`. | El navegador usa por defecto `box-sizing: content-box` y suma el relleno al ancho total. | Añadir `* { box-sizing: border-box; }` al inicio de la hoja de estilos. |
| `align-items: center` no centra horizontalmente los elementos. | En un contenedor `flex` en fila (`row`), `align-items` controla el eje vertical (cruzado), no el horizontal. | Usar `justify-content: center` para centrar en el eje principal (horizontal). |
| Los márgenes verticales de dos párrafos seguidos no se suman. | CSS aplica colapso de márgenes (*margin collapse*) entre bloques adyacentes, prevaleciendo el mayor. | Usar `gap` dentro de un contenedor `flex` o `grid`, o aplicar solo `margin-bottom`. |
