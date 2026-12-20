#!/usr/bin/env python3
"""Benchmark automático de modelos locales de Ollama con los 16 prompts del informe.

Descubre los modelos descargados en Ollama, ejecuta en orden los 16 prompts
extraídos del PDF y va añadiendo incrementalmente las respuestas y métricas de
cada prompt a un archivo de texto por modelo.

Parámetros por defecto para garantizar una comparativa justa:
  - temperature = 0.2
  - think       = False (sin razonamiento)
  - num_ctx     = 8196
"""

from __future__ import annotations

import argparse
from dataclasses import dataclass
from datetime import datetime
import json
import os
from pathlib import Path
import re
import sys
import time
from typing import Any
import urllib.error
import urllib.request


DEFAULT_OLLAMA_URL = os.environ.get("OLLAMA_HOST", "http://localhost:11434")
if not DEFAULT_OLLAMA_URL.startswith(("http://", "https://")):
    DEFAULT_OLLAMA_URL = f"http://{DEFAULT_OLLAMA_URL}"

DEFAULT_TEMPERATURE = 0.2
DEFAULT_NUM_CTX = 16392
DEFAULT_TIMEOUT_SECONDS = 600


@dataclass(frozen=True)
class PromptSpec:
    """Representa un prompt del benchmark con su número, título y enunciado."""

    number: int
    title: str
    text: str


PROMPTS: tuple[PromptSpec, ...] = (
    PromptSpec(
        number=1,
        title="Python (Algoritmia, Concurrencia y Manejo de Errores)",
        text=(
            "Escribe un script en Python 3.11+ usando asyncio y httpx (sin librerías externas "
            "adicionales) que consulte concurrentemente una lista de 50 URLs.\n"
            "Restricciones estrictas:\n"
            "a. Limita la concurrencia máxima a 5 peticiones simultáneas usando asyncio.Semaphore.\n"
            "b. Implementa un reintento con exponential backoff (máximo 3 intentos) únicamente si "
            "el código HTTP es 429 o 503.\n"
            "c. Si una petición tarda más de 3 segundos, cancélala y registra el error sin "
            "detener el resto de tareas.\n"
            "d. Devuelve exclusivamente el código listo para ejecutar con tipado estático (typing) "
            "completo y una función main() de ejemplo. No incluyas explicaciones previas ni "
            "posteriores."
        ),
    ),
    PromptSpec(
        number=2,
        title="Java (Depuración y Concurrencia/Memoria)",
        text=(
            "Analiza el siguiente fragmento de código en Java 17 y encuentra los 3 fallos críticos "
            "(relacionados con concurrencia, gestión de recursos y lógica) que provocarían fallos "
            "en producción bajo alta carga:\n\n"
            "```java\n"
            "public class CacheManager {\n"
            "    private static Map<String, String> cache = new HashMap<>();\n\n"
            "    public String getOrLoad(String key, Path filePath) throws IOException {\n"
            "        if (!cache.containsKey(key)) {\n"
            "            BufferedReader reader = new BufferedReader(new FileReader(filePath.toFile()));\n"
            "            String content = reader.readLine();\n"
            "            cache.put(key, content);\n"
            "        }\n"
            "        return cache.get(key);\n"
            "    }\n"
            "}\n"
            "```\n\n"
            "Formato de salida: Lista los 3 problemas ordenados por gravedad, explica qué excepción "
            "o comportamiento anómalo causan, y proporciona la clase refactorizada usando "
            "ConcurrentHashMap, try-with-resources y lectura completa del archivo."
        ),
    ),
    PromptSpec(
        number=3,
        title="HTML5 y CSS3 Moderno (Maquetación y Semántica)",
        text=(
            "Crea el código HTML5 semántico y CSS3 moderno (en un único bloque HTML con <style> "
            "interno) para un panel de tarjetas de estado de servidores (dashboard).\n"
            "Requisitos técnicos:\n"
            "a. Usa etiquetas semánticas (<main>, <section>, <article>, <header>), cero <div> "
            "innecesarios.\n"
            "b. Implementa una rejilla responsiva con CSS Grid (repeat(auto-fit, minmax(280px, 1fr))) "
            "sin usar media queries basadas en el viewport.\n"
            "c. Utiliza variables CSS (--var) para el esquema de color y el selector moderno :has() "
            "para cambiar el borde de toda la tarjeta a rojo automáticamente cuando contenga un "
            'elemento <span class="status-error">.\n'
            "d. Incluye 3 tarjetas de ejemplo (dos operativas y una con error) con métricas de "
            "CPU y RAM."
        ),
    ),
    PromptSpec(
        number=4,
        title="Scripting en Linux / Bash (Automatización y Seguridad)",
        text=(
            "Escribe un script en Bash robusto para Ubuntu Server que automatice copias de seguridad "
            "incrementales de /var/www/html hacia /mnt/backups usando rsync.\n"
            "Condiciones obligatorias:\n"
            "- Activa el modo estricto (set -euo pipefail).\n"
            "- Verifica antes de empezar que /mnt/backups es un punto de montaje activo "
            "(mountpoint) y que tiene al menos 5 GB libres; si no, aborta registrando el error en "
            "syslog mediante logger.\n"
            "- Excluye cualquier directorio llamado cache o node_modules.\n"
            "- Elimina backups antiguos de más de 14 días manejando correctamente rutas con espacios."
        ),
    ),
    PromptSpec(
        number=5,
        title="MySQL 8.x (Optimización de Consultas e Índices)",
        text=(
            "En una base de datos MySQL 8.0 tenemos una tabla registros_acceso con 15 millones de "
            "filas:\n\n"
            "```sql\n"
            "CREATE TABLE registros_acceso (\n"
            "    id BIGINT AUTO_INCREMENT PRIMARY KEY,\n"
            "    usuario_id INT NOT NULL,\n"
            "    ip_origen VARCHAR(45),\n"
            "    fecha_acceso DATETIME NOT NULL,\n"
            "    estado ENUM('OK', 'FAIL') NOT NULL,\n"
            "    INDEX idx_fecha (fecha_acceso)\n"
            ") ENGINE=InnoDB;\n"
            "```\n\n"
            "Un desarrollador ejecuta esta consulta y tarda 18 segundos:\n\n"
            "```sql\n"
            "SELECT usuario_id, COUNT(*) AS intentos\n"
            "FROM registros_acceso\n"
            "WHERE YEAR(fecha_acceso) = 2026 AND MONTH(fecha_acceso) = 10 AND estado = 'FAIL'\n"
            "GROUP BY usuario_id\n"
            "HAVING intentos > 5;\n"
            "```\n\n"
            "Explica por qué MySQL ignora idx_fecha en esa consulta, reescribe la consulta para que "
            "sea SARGable (aproveche índices) y define el índice compuesto óptimo que cubra tanto el "
            "filtrado como la agrupación (covering index)."
        ),
    ),
    PromptSpec(
        number=6,
        title="Docker y Docker Compose (Seguridad y Buenas Prácticas)",
        text=(
            "Genera un Dockerfile multi-etapa (multi-stage) y un docker-compose.yml para desplegar "
            "una API en Python (FastAPI con Uvicorn) detrás de un proxy inverso Nginx.\n"
            "Requisitos de arquitectura:\n"
            "a. La imagen de Python debe basarse en python:3.12-slim, instalar dependencias en una "
            "etapa builder y ejecutarse en la etapa final bajo un usuario sin privilegios (appuser, "
            "UID 10001).\n"
            "b. En docker-compose.yml, el contenedor de FastAPI no debe exponer puertos al host "
            "(ports), solo comunicarse con Nginx mediante una red interna aislada.\n"
            "c. Configura un healthcheck real en ambos servicios y limita la memoria máxima del "
            "contenedor Python a 512 MB."
        ),
    ),
    PromptSpec(
        number=7,
        title="Análisis de Logs y Diagnóstico de Sistemas (Razonamiento Cruzado)",
        text=(
            "Actúa como administrador de sistemas Linux senior. Analiza los siguientes extractos de "
            "logs ocurridos en un mismo servidor y determina la secuencia cronológica exacta de "
            "causa y efecto:\n\n"
            "Log 1 (/var/log/syslog):\n"
            "Nov 23 03:14:02 srv-prod kernel: [89412.451] Out of memory: Killed process 4812 "
            "(mysqld) total-vm:6142892kB, anon-rss:4891200kB, file-rss:0kB\n\n"
            "Log 2 (/var/log/nginx/error.log):\n"
            "2026/11/23 03:14:05 [error] 1120#1120: *94812 connect() failed (111: Connection "
            "refused) while connecting to upstream, client: 185.220.101.4, server: "
            'api.ejemplo.local, request: "POST /api/v1/login HTTP/1.1", upstream: '
            '"http://127.0.0.1:8000/api/v1/login"\n\n'
            "Log 3 (/var/log/app/backend.log):\n"
            "2026-11-23 03:14:03,118 CRITICAL [uvicorn] sqlalchemy.exc.OperationalError: "
            "(pymysql.err.OperationalError) (2006, 'MySQL server has gone away') -> Exiting worker "
            "process.\n\n"
            "Entrega:\n"
            "a. Explica qué ocurrió en cada segundo (03:14:02, 03:14:03, 03:14:05).\n"
            "b. Indica cuál fue el desencadenante real y qué dos medidas técnicas aplicarías a nivel "
            "de sistema operativo y base de datos para evitar que vuelva a suceder."
        ),
    ),
    PromptSpec(
        number=8,
        title="Python (Procesamiento de datos y validación)",
        text=(
            "Escribe una función en Python llamada procesar_notas(alumnos) que reciba una lista de "
            "diccionarios con el formato [{'nombre': 'Ana', 'nota': 8.5}, {'nombre': 'Luis', "
            "'nota': 4.2}, ...].\n"
            "Requisitos:\n"
            "a. Ignora o filtra cualquier registro cuya nota sea menor que 0 o mayor que 10.\n"
            "b. Devuelve un nuevo diccionario con tres claves: 'aprobados' (lista de nombres con "
            "nota >= 5), 'suspensos' (lista de nombres con nota < 5) y 'media' (nota media de los "
            "registros válidos redondeada a 2 decimales).\n"
            "c. Incluye un bloque if __name__ == '__main__': con datos de prueba para verificar su "
            "funcionamiento. Devuelve solo el código, sin texto adicional."
        ),
    ),
    PromptSpec(
        number=9,
        title="Java (Depuración de errores comunes)",
        text=(
            "El siguiente método en Java tiene 3 errores (de compilación, de ejecución y de lógica) "
            "cuando intenta buscar un usuario en una lista y comprobar si es administrador. "
            "Identifícalos y escribe el código corregido:\n\n"
            "```java\n"
            "public boolean esAdmin(List<String> usuarios, String buscado) {\n"
            "    for (int i = 0; i <= usuarios.size(); i++) {\n"
            "        String actual = usuarios.get(i);\n"
            '        if (actual == buscado && actual.startsWith("ADMIN_")) {\n'
            "            return true;\n"
            "        }\n"
            "    }\n"
            "    return false;\n"
            "}\n"
            "```"
        ),
    ),
    PromptSpec(
        number=10,
        title="HTML5 y CSS3 (Diseño responsivo y componentes básicos)",
        text=(
            "Crea una página HTML5 completa (con el CSS dentro de <style>) que muestre una barra de "
            "navegación superior y una sección con 3 tarjetas de precios (Básico, Pro, Empresa).\n"
            "Requisitos:\n"
            "a. Usa etiquetas semánticas (<header>, <nav>, <main>, <section>, <article>).\n"
            "b. La barra de navegación debe tener el logotipo a la izquierda y 3 enlaces a la "
            "derecha usando Flexbox.\n"
            "c. Las 3 tarjetas deben verse en fila en pantallas grandes y apilarse en una columna "
            "en pantallas menores de 768px.\n"
            "d. Destaca la tarjeta 'Pro' con un borde de color distinto y una ligera sombra."
        ),
    ),
    PromptSpec(
        number=11,
        title="Scripting en Linux / Bash (Tareas de administración diaria)",
        text=(
            "Escribe un script en Bash que reciba la ruta de un directorio como primer argumento "
            "($1).\n"
            "El script debe hacer lo siguiente:\n"
            "a. Comprobar si se ha pasado un argumento y si el directorio existe; si no, mostrar un "
            "mensaje de uso y salir con código 1.\n"
            "b. Buscar todos los archivos con extensión .log dentro de ese directorio (sin entrar en "
            "subdirectorios) que pesen más de 10 MB.\n"
            "c. Comprimir cada archivo encontrado con gzip y mostrar por pantalla cuántos archivos "
            "se comprimieron en total."
        ),
    ),
    PromptSpec(
        number=12,
        title="MySQL (Consultas SQL y JOINs)",
        text=(
            "Dadas estas dos tablas en MySQL:\n"
            "- clientes (id, nombre, ciudad, activo)\n"
            "- pedidos (id, cliente_id, fecha, total)\n"
            "Escribe una consulta SQL que muestre el nombre del cliente, su ciudad, el número total "
            "de pedidos que ha hecho y el importe total gastado, cumpliendo estas condiciones:\n"
            "a. Solo clientes que estén activos (activo = 1).\n"
            "b. Solo pedidos realizados durante el año 2026.\n"
            "c. Mostrar únicamente los clientes que hayan gastado más de 500 € en total, ordenados "
            "de mayor a menor gasto."
        ),
    ),
    PromptSpec(
        number=13,
        title="Docker / Docker Compose (Despliegue de entorno web básico)",
        text=(
            "Escribe un archivo docker-compose.yml sencillo para levantar un entorno de desarrollo "
            "con WordPress y MariaDB.\n"
            "Requisitos:\n"
            "a. Usa las imágenes oficiales wordpress:latest y mariadb:10.11.\n"
            "b. Configura las variables de entorno necesarias para que WordPress se conecte "
            "automáticamente a la base de datos.\n"
            "c. Crea un volumen persistente para los datos de MariaDB y otro para la carpeta "
            "wp-content de WordPress.\n"
            "d. Expón WordPress en el puerto 8080 del equipo anfitrión y configura restart: "
            "unless-stopped en ambos servicios."
        ),
    ),
    PromptSpec(
        number=14,
        title="Análisis de Logs (Lectura e interpretación básica)",
        text=(
            "Revisa estas líneas de un registro de acceso de un servidor web Apache/Nginx y responde "
            "a las preguntas:\n\n"
            "```\n"
            '192.168.1.45 - - [23/Nov/2026:10:15:01 +0100] "GET /index.html HTTP/1.1" 200 4512\n'
            '45.33.22.11 - - [23/Nov/2026:10:15:04 +0100] "POST /wp-login.php HTTP/1.1" 200 1820\n'
            '45.33.22.11 - - [23/Nov/2026:10:15:05 +0100] "POST /wp-login.php HTTP/1.1" 200 1820\n'
            '45.33.22.11 - - [23/Nov/2026:10:15:06 +0100] "POST /wp-login.php HTTP/1.1" 200 1820\n'
            '192.168.1.80 - - [23/Nov/2026:10:15:10 +0100] "GET /productos/tarifas.pdf HTTP/1.1" 404 512\n'
            '192.168.1.45 - - [23/Nov/2026:10:15:12 +0100] "GET /contacto.html HTTP/1.1" 500 1024\n'
            "```\n\n"
            "Responde brevemente:\n"
            "a. ¿Qué IP está realizando un posible ataque de fuerza bruta y sobre qué archivo?\n"
            "b. ¿Qué error sufrió el usuario 192.168.1.80 y qué significa el código HTTP que recibió?\n"
            "c. ¿Cuál de los eventos indica un fallo interno del servidor o de su código backend?"
        ),
    ),
    PromptSpec(
        number=15,
        title="Planteamiento de ejercicios prácticos (Progresivos y evaluables)",
        text=(
            "Actúa como profesor de informática en Formación Profesional. Redacta una ficha de "
            "práctica evaluable para el alumnado sobre consultas SQL de selección y agrupación "
            "(SELECT, WHERE, GROUP BY, HAVING, JOIN) utilizando un escenario realista de gestión de "
            "una biblioteca o tienda online.\n"
            "Estructura obligatoria de la ficha:\n"
            "a. Contexto y esquema de tablas: Define 3 tablas relacionadas (indicando claves "
            "primarias y foráneas) con nombres de campos claros en español.\n"
            "b. Batería de 6 ejercicios progresivos: Ordenados de menor a mayor dificultad (los 2 "
            "primeros de consulta simple y filtros, los 2 siguientes con JOIN, y los 2 últimos con "
            "funciones de agregación, GROUP BY y HAVING). No incluyas las soluciones SQL junto a "
            "los enunciados.\n"
            "c. Requisitos de entrega: Indica qué archivo deben entregar (.sql), cómo deben "
            "comentar cada ejercicio dentro del script y un baremo de puntuación claro que sume "
            "10 puntos."
        ),
    ),
    PromptSpec(
        number=16,
        title="Generación de apuntes teóricos (Claridad, ejemplos y estructura)",
        text=(
            "Redacta unos apuntes didácticos, claros y directos sobre el modelo de cajas (Box Model) "
            "y el posicionamiento básico con Flexbox en CSS3, dirigidos a estudiantes que están "
            "empezando a maquetar páginas web.\n"
            "Requisitos de contenido y formato:\n"
            "a. Explicación visual y directa: Explica content, padding, border, margin y la "
            "propiedad box-sizing: border-box sin párrafos excesivamente largos, usando listas con "
            "viñetas y negritas para los conceptos clave.\n"
            "b. Dos ejemplos prácticos comentados: Un ejemplo sencillo de una tarjeta con "
            "box-sizing: border-box y otro de una barra de navegación horizontal con Flexbox "
            "(display: flex, justify-content, align-items, gap). Cada bloque de código debe tener "
            "comentarios explicando qué hace cada propiedad.\n"
            "c. Sección 'Errores frecuentes': Incluye una tabla comparativa con 3 fallos habituales "
            "de principiantes (por ejemplo, olvidar box-sizing o confundir ejes en Flexbox), por "
            "qué ocurren y cómo solucionarlos."
        ),
    ),
)


@dataclass
class ModelInfo:
    """Metadatos de un modelo descargado en Ollama."""

    name: str
    size_bytes: int
    parameter_size: str
    quantization: str
    family: str
    capabilities: list[str]
    thinking_spec: dict[str, Any] | None


@dataclass
class PromptResult:
    """Resultado y métricas de la ejecución de un prompt."""

    prompt: PromptSpec
    ok: bool
    response_text: str
    thinking_text: str
    error_message: str
    done_reason: str
    wall_seconds: float
    ttft_seconds: float | None
    load_seconds: float
    prompt_eval_count: int
    eval_count: int
    eval_seconds: float
    tokens_per_second: float


def sanitize_filename(model_name: str, keep_colon: bool = False) -> str:
    """Convierte el nombre del modelo en un nombre de archivo seguro."""
    safe = model_name.replace("/", "_")
    if not keep_colon:
        safe = safe.replace(":", "_")
    safe = re.sub(r'[*?"<>|\\]', "_", safe)
    return f"{safe}.txt"


def api_request_json(
    base_url: str,
    path: str,
    payload: dict[str, Any] | None = None,
    timeout: int = 30,
) -> dict[str, Any]:
    """Realiza una petición GET o POST JSON contra la API de Ollama."""
    url = f"{base_url.rstrip('/')}{path}"
    if payload is None:
        req = urllib.request.Request(url, method="GET")
    else:
        data = json.dumps(payload).encode("utf-8")
        req = urllib.request.Request(
            url,
            data=data,
            headers={"Content-Type": "application/json"},
            method="POST",
        )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode("utf-8"))


def fetch_downloaded_models(base_url: str) -> list[ModelInfo]:
    """Obtiene la lista de modelos descargados en Ollama y sus capacidades."""
    tags_data = api_request_json(base_url, "/api/tags", timeout=30)
    raw_models = tags_data.get("models", [])
    models: list[ModelInfo] = []

    for entry in raw_models:
        name = entry.get("name") or entry.get("model")
        if not name:
            continue

        details = entry.get("details") or {}
        capabilities = list(entry.get("capabilities") or [])
        thinking_spec: dict[str, Any] | None = None

        try:
            show_data = api_request_json(base_url, "/api/show", {"model": name}, timeout=30)
            if not capabilities:
                capabilities = list(show_data.get("capabilities") or [])
            thinking_spec = show_data.get("thinking")
        except Exception:
            pass

        # Si conocemos las capacidades y el modelo no soporta completion (ej. solo embeddings), se omite.
        if capabilities and "completion" not in capabilities:
            print(f"[AVISO] Omitiendo '{name}' porque no soporta completion (capabilities={capabilities}).")
            continue

        models.append(
            ModelInfo(
                name=name,
                size_bytes=int(entry.get("size") or 0),
                parameter_size=str(details.get("parameter_size") or "?"),
                quantization=str(details.get("quantization_level") or "?"),
                family=str(details.get("family") or "?"),
                capabilities=capabilities,
                thinking_spec=thinking_spec,
            )
        )

    return models


def sort_models(models: list[ModelInfo], order: str) -> list[ModelInfo]:
    """Ordena los modelos según el criterio elegido."""
    if order == "size":
        return sorted(models, key=lambda m: (m.size_bytes, m.name.lower()))
    if order == "name":
        return sorted(models, key=lambda m: m.name.lower())
    return models


def parse_prompt_selection(specs: list[str] | None) -> list[PromptSpec]:
    """Convierte argumentos como ['1-5', '15', '16'] en la lista ordenada de prompts."""
    if not specs:
        return list(PROMPTS)

    selected_nums: set[int] = set()
    max_num = len(PROMPTS)
    for raw in specs:
        for token in raw.split(","):
            token = token.strip()
            if not token:
                continue
            if "-" in token:
                parts = token.split("-", 1)
                start, end = int(parts[0]), int(parts[1])
                if start > end or start < 1 or end > max_num:
                    raise ValueError(f"Rango de prompts inválido: '{token}' (válido 1-{max_num})")
                selected_nums.update(range(start, end + 1))
            else:
                num = int(token)
                if num < 1 or num > max_num:
                    raise ValueError(f"Número de prompt inválido: {num} (válido 1-{max_num})")
                selected_nums.add(num)

    return [p for p in PROMPTS if p.number in selected_nums]


def run_chat_stream(
    base_url: str,
    model_name: str,
    prompt: PromptSpec,
    temperature: float,
    num_ctx: int,
    num_predict: int,
    keep_alive: str | int,
    timeout: int,
    send_think_false: bool = True,
) -> PromptResult:
    """Ejecuta un prompt en modo streaming contra /api/chat y recoge respuesta y métricas."""
    options: dict[str, Any] = {
        "temperature": temperature,
        "num_ctx": num_ctx,
    }
    if num_predict >= 0:
        options["num_predict"] = num_predict

    payload: dict[str, Any] = {
        "model": model_name,
        "messages": [{"role": "user", "content": prompt.text}],
        "stream": True,
        "options": options,
        "keep_alive": keep_alive,
    }
    if send_think_false:
        payload["think"] = False

    url = f"{base_url.rstrip('/')}/api/chat"
    req = urllib.request.Request(
        url,
        data=json.dumps(payload).encode("utf-8"),
        headers={"Content-Type": "application/json"},
        method="POST",
    )

    t_start = time.monotonic()
    ttft: float | None = None
    content_parts: list[str] = []
    thinking_parts: list[str] = []
    final_chunk: dict[str, Any] = {}

    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            for raw_line in resp:
                line = raw_line.decode("utf-8").strip()
                if not line:
                    continue
                chunk = json.loads(line)
                if chunk.get("error"):
                    raise RuntimeError(str(chunk["error"]))

                msg = chunk.get("message") or {}
                c_part = msg.get("content") or ""
                t_part = msg.get("thinking") or ""

                if c_part:
                    if ttft is None:
                        ttft = time.monotonic() - t_start
                    content_parts.append(c_part)
                if t_part:
                    thinking_parts.append(t_part)

                if chunk.get("done"):
                    final_chunk = chunk
                    break

    except urllib.error.HTTPError as exc:
        body = exc.read().decode("utf-8", errors="replace")
        if send_think_false and exc.code == 400 and "think" in body.lower():
            return run_chat_stream(
                base_url=base_url,
                model_name=model_name,
                prompt=prompt,
                temperature=temperature,
                num_ctx=num_ctx,
                num_predict=num_predict,
                keep_alive=keep_alive,
                timeout=timeout,
                send_think_false=False,
            )
        wall = time.monotonic() - t_start
        return PromptResult(
            prompt=prompt,
            ok=False,
            response_text="",
            thinking_text="",
            error_message=f"HTTP {exc.code}: {body.strip()}",
            done_reason="error",
            wall_seconds=wall,
            ttft_seconds=None,
            load_seconds=0.0,
            prompt_eval_count=0,
            eval_count=0,
            eval_seconds=0.0,
            tokens_per_second=0.0,
        )
    except Exception as exc:
        wall = time.monotonic() - t_start
        return PromptResult(
            prompt=prompt,
            ok=False,
            response_text="".join(content_parts).strip(),
            thinking_text="".join(thinking_parts).strip(),
            error_message=str(exc),
            done_reason="error",
            wall_seconds=wall,
            ttft_seconds=ttft,
            load_seconds=0.0,
            prompt_eval_count=0,
            eval_count=0,
            eval_seconds=0.0,
            tokens_per_second=0.0,
        )

    wall = time.monotonic() - t_start
    load_ns = int(final_chunk.get("load_duration") or 0)
    eval_ns = int(final_chunk.get("eval_duration") or 0)
    prompt_eval_count = int(final_chunk.get("prompt_eval_count") or 0)
    eval_count = int(final_chunk.get("eval_count") or 0)
    done_reason = str(final_chunk.get("done_reason") or "stop")

    eval_seconds = eval_ns / 1e9
    load_seconds = load_ns / 1e9
    tps = (eval_count / eval_seconds) if eval_seconds > 0 else 0.0

    response_text = "".join(content_parts).strip()
    thinking_text = "".join(thinking_parts).strip()

    extra_note = ""
    if not send_think_false:
        extra_note = " (aviso: el modelo rechazó think=false en API; ejecutado sin parámetro think)"

    return PromptResult(
        prompt=prompt,
        ok=True,
        response_text=response_text,
        thinking_text=thinking_text,
        error_message=extra_note,
        done_reason=done_reason,
        wall_seconds=wall,
        ttft_seconds=ttft,
        load_seconds=load_seconds,
        prompt_eval_count=prompt_eval_count,
        eval_count=eval_count,
        eval_seconds=eval_seconds,
        tokens_per_second=tps,
    )


def append_and_sync(path: Path, text: str) -> None:
    """Añade texto al archivo y fuerza escritura inmediata a disco."""
    with path.open("a", encoding="utf-8") as fh:
        fh.write(text)
        fh.flush()
        os.fsync(fh.fileno())


def read_completed_prompts(path: Path) -> set[int]:
    """Detecta qué números de prompt ya terminaron correctamente en un archivo existente."""
    if not path.exists():
        return set()
    completed: set[int] = set()
    current_prompt: int | None = None
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        m_prompt = re.match(r"^PROMPT\s+(\d+)/\d+:", line)
        if m_prompt:
            current_prompt = int(m_prompt.group(1))
            continue
        if current_prompt is not None and line.startswith("Métricas: estado=OK"):
            completed.add(current_prompt)
            current_prompt = None
    return completed


def format_model_header(
    model: ModelInfo,
    base_url: str,
    temperature: float,
    num_ctx: int,
    num_predict: int,
) -> str:
    """Genera la cabecera inicial del documento de resultados de un modelo."""
    size_gb = model.size_bytes / (1024**3) if model.size_bytes else 0.0
    caps_str = ", ".join(model.capabilities) if model.capabilities else "desconocidas"
    thinking_info = ""
    if model.thinking_spec is not None:
        values = model.thinking_spec.get("values", [])
        caps_str += f" (thinking values={values})"
        if False not in values:
            thinking_info = (
                "\nAviso thinking  : Este modelo no admite desactivar thinking nativamente "
                f"(values={values}); se envió think=false en la petición."
            )

    max_tok_str = "sin límite (hasta num_ctx)" if num_predict < 0 else str(num_predict)
    return (
        "=" * 80 + "\n"
        f"BENCHMARK OLLAMA - MODELO: {model.name}\n"
        + "=" * 80 + "\n"
        f"Fecha inicio    : {datetime.now().strftime('%Y-%m-%d %H:%M:%S')}\n"
        f"URL Ollama      : {base_url}\n"
        f"Parámetros      : temperature={temperature} | think=false | num_ctx={num_ctx} | num_predict={max_tok_str}\n"
        f"Modelo          : familia={model.family} | parámetros={model.parameter_size} | "
        f"quant={model.quantization} | tamaño={size_gb:.2f} GB\n"
        f"Capacidades     : {caps_str}"
        f"{thinking_info}\n"
        + "=" * 80 + "\n"
    )


def format_prompt_block(result: PromptResult, total_prompts: int, include_thinking: bool) -> str:
    """Formatea el bloque de resultado de un prompt para añadirlo al documento."""
    ttft_str = f"{result.ttft_seconds:.2f}s" if result.ttft_seconds is not None else "N/A"
    lines = [
        "\n" + "-" * 80,
        f"PROMPT {result.prompt.number}/{total_prompts}: {result.prompt.title}",
        "-" * 80,
    ]

    if result.ok:
        metrics = (
            f"Métricas: estado=OK ({result.done_reason}) | duración={result.wall_seconds:.2f}s "
            f"(carga={result.load_seconds:.2f}s) | TTFT={ttft_str} | "
            f"prompt_tokens={result.prompt_eval_count} | gen_tokens={result.eval_count} | "
            f"velocidad={result.tokens_per_second:.2f} tok/s"
        )
        if result.thinking_text:
            metrics += f" | thinking_recibido={len(result.thinking_text)} chars"
        if result.error_message:
            metrics += result.error_message
        lines.append(metrics)
        if include_thinking and result.thinking_text:
            lines.append("\n[Thinking]\n" + result.thinking_text)
        lines.append("\n[Respuesta]")
        if result.response_text:
            lines.append(result.response_text)
        else:
            lines.append("[AVISO: El modelo devolvió una respuesta vacía en content]")
    else:
        lines.append(
            f"Métricas: estado=ERROR | duración={result.wall_seconds:.2f}s | detalle={result.error_message}"
        )
        if result.response_text:
            lines.append("\n[Respuesta parcial]\n" + result.response_text)

    lines.append("")
    return "\n".join(lines)


def format_model_footer(model_name: str, results: list[PromptResult], total_prompts: int) -> str:
    """Genera el resumen final de ejecución para un modelo."""
    ok_results = [r for r in results if r.ok]
    errors = len(results) - len(ok_results)
    total_gen_tokens = sum(r.eval_count for r in ok_results)
    total_eval_seconds = sum(r.eval_seconds for r in ok_results)
    avg_tps = (total_gen_tokens / total_eval_seconds) if total_eval_seconds > 0 else 0.0
    total_wall = sum(r.wall_seconds for r in results)

    return (
        "\n" + "=" * 80 + "\n"
        f"RESUMEN FINAL - MODELO: {model_name}\n"
        + "=" * 80 + "\n"
        f"Prompts ejecutados  : {len(ok_results)}/{total_prompts} (errores: {errors})\n"
        f"Tokens generados    : {total_gen_tokens}\n"
        f"Velocidad media     : {avg_tps:.2f} tok/s\n"
        f"Duración total      : {total_wall:.2f}s\n"
        f"Fecha fin           : {datetime.now().strftime('%Y-%m-%d %H:%M:%S')}\n"
        + "=" * 80 + "\n"
    )


def build_arg_parser() -> argparse.ArgumentParser:
    """Construye el parser de argumentos de línea de comandos."""
    script_dir = Path(__file__).resolve().parent
    parser = argparse.ArgumentParser(
        description="Ejecuta los 16 prompts del PDF en orden sobre todos los modelos descargados en Ollama."
    )
    parser.add_argument(
        "--url",
        default=DEFAULT_OLLAMA_URL,
        help=f"URL base de la API de Ollama (por defecto: {DEFAULT_OLLAMA_URL}).",
    )
    parser.add_argument(
        "-o",
        "--output-dir",
        type=Path,
        default=script_dir / "resultados",
        help="Directorio donde se guardarán los archivos .txt de cada modelo (por defecto: ./resultados).",
    )
    parser.add_argument(
        "--models",
        nargs="+",
        help="Lista opcional de modelos específicos a probar (si se omite, prueba todos los descargados).",
    )
    parser.add_argument(
        "--prompts",
        nargs="+",
        help="Subconjunto opcional de prompts a ejecutar, ej: 1-5 15 16 (por defecto: todos 1-16).",
    )
    parser.add_argument(
        "--sort",
        choices=("size", "name", "none"),
        default="size",
        help="Orden de ejecución de los modelos: size (menor a mayor, defecto), name o none.",
    )
    parser.add_argument(
        "--temperature",
        type=float,
        default=DEFAULT_TEMPERATURE,
        help=f"Temperatura de generación (por defecto: {DEFAULT_TEMPERATURE}).",
    )
    parser.add_argument(
        "--num-ctx",
        type=int,
        default=DEFAULT_NUM_CTX,
        help=f"Tamaño de ventana de contexto (por defecto: {DEFAULT_NUM_CTX}).",
    )
    parser.add_argument(
        "--num-predict",
        type=int,
        default=-1,
        help="Límite máximo de tokens generados por prompt (-1 = sin límite fijo, defecto).",
    )
    parser.add_argument(
        "--timeout",
        type=int,
        default=DEFAULT_TIMEOUT_SECONDS,
        help=f"Timeout de lectura HTTP en segundos por petición (por defecto: {DEFAULT_TIMEOUT_SECONDS}).",
    )
    parser.add_argument(
        "--resume",
        action="store_true",
        help="Reanuda archivos existentes omitiendo los prompts que ya terminaron con estado=OK.",
    )
    parser.add_argument(
        "--keep-colon",
        action="store_true",
        help="Mantiene ':' en los nombres de archivo en lugar de reemplazarlos por '_' (solo Linux/macOS).",
    )
    parser.add_argument(
        "--include-thinking",
        action="store_true",
        help="Si algún modelo devuelve contenido en el campo 'thinking', lo añade también al archivo.",
    )
    parser.add_argument(
        "--keep-loaded",
        action="store_true",
        help="No descarga el modelo de la VRAM al terminar sus prompts (keep_alive=-1).",
    )
    parser.add_argument(
        "--list-models",
        action="store_true",
        help="Muestra los modelos detectados en Ollama y sale sin ejecutar prompts.",
    )
    return parser


def main() -> int:
    """Punto de entrada principal del benchmark."""
    parser = build_arg_parser()
    args = parser.parse_args()

    try:
        prompts = parse_prompt_selection(args.prompts)
    except ValueError as exc:
        print(f"[ERROR] {exc}", file=sys.stderr)
        return 2

    try:
        models = fetch_downloaded_models(args.url)
    except Exception as exc:
        print(f"[ERROR] No se pudo conectar con Ollama en {args.url}: {exc}", file=sys.stderr)
        return 1

    if args.models:
        wanted = set(args.models)
        available = {m.name for m in models}
        missing = sorted(wanted - available)
        if missing:
            print(f"[ERROR] Modelos no encontrados en Ollama: {', '.join(missing)}", file=sys.stderr)
            return 2
        models = [m for m in models if m.name in wanted]

    models = sort_models(models, args.sort)

    if not models:
        print("[AVISO] No hay modelos descargados disponibles para probar.")
        return 0

    print(f"Conectado a Ollama en {args.url}")
    print(f"Configuración justa: temperature={args.temperature} | think=false | num_ctx={args.num_ctx}")
    print(f"Modelos a evaluar ({len(models)}):")
    for idx, m in enumerate(models, start=1):
        size_gb = m.size_bytes / (1024**3) if m.size_bytes else 0.0
        out_name = sanitize_filename(m.name, keep_colon=args.keep_colon)
        print(f"  {idx:2d}. {m.name:25s} ({m.parameter_size}, {size_gb:5.2f} GB) -> {out_name}")

    if args.list_models:
        return 0

    args.output_dir.mkdir(parents=True, exist_ok=True)
    print(f"\nGuardando resultados en: {args.output_dir.resolve()}")
    print(f"Prompts a ejecutar por modelo: {len(prompts)} ({', '.join(str(p.number) for p in prompts)})\n")

    try:
        for m_idx, model in enumerate(models, start=1):
            out_file = args.output_dir / sanitize_filename(model.name, keep_colon=args.keep_colon)
            completed: set[int] = set()

            if args.resume and out_file.exists():
                completed = read_completed_prompts(out_file)
                if len(completed) >= len(prompts) and all(p.number in completed for p in prompts):
                    print(f"[{m_idx}/{len(models)}] {model.name}: ya completado previamente ({out_file.name}).")
                    continue
                print(
                    f"[{m_idx}/{len(models)}] Reanudando {model.name} -> {out_file.name} "
                    f"({len(completed)} prompts ya completados)"
                )
            else:
                out_file.write_text(
                    format_model_header(
                        model=model,
                        base_url=args.url,
                        temperature=args.temperature,
                        num_ctx=args.num_ctx,
                        num_predict=args.num_predict,
                    ),
                    encoding="utf-8",
                )
                print(f"[{m_idx}/{len(models)}] Evaluando {model.name} -> {out_file.name}")

            pending_prompts = [p for p in prompts if p.number not in completed]
            model_results: list[PromptResult] = []

            for p_idx, prompt in enumerate(pending_prompts, start=1):
                is_last_for_model = p_idx == len(pending_prompts)
                keep_alive: str | int = (
                    -1 if args.keep_loaded else (0 if is_last_for_model else "15m")
                )

                print(
                    f"  -> Prompt {prompt.number:2d}/{len(PROMPTS)} ({prompt.title})... ",
                    end="",
                    flush=True,
                )
                res = run_chat_stream(
                    base_url=args.url,
                    model_name=model.name,
                    prompt=prompt,
                    temperature=args.temperature,
                    num_ctx=args.num_ctx,
                    num_predict=args.num_predict,
                    keep_alive=keep_alive,
                    timeout=args.timeout,
                )
                model_results.append(res)

                block = format_prompt_block(
                    result=res,
                    total_prompts=len(PROMPTS),
                    include_thinking=args.include_thinking,
                )
                append_and_sync(out_file, block)

                if res.ok:
                    print(
                        f"OK ({res.eval_count} tok, {res.tokens_per_second:.1f} tok/s, "
                        f"{res.wall_seconds:.1f}s)"
                    )
                else:
                    print(f"ERROR ({res.error_message})")

            if not args.resume:
                append_and_sync(out_file, format_model_footer(model.name, model_results, len(PROMPTS)))
            print(f"  [Completado {model.name}] -> {out_file}\n")

    except KeyboardInterrupt:
        print("\n[INTERRUMPIDO] Ejecución detenida por el usuario.")
        print("Los resultados ya generados se han guardado. Puedes continuar con: --resume")
        return 130

    print("Benchmark finalizado para todos los modelos.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
