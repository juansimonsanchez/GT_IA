# Guía Técnica: Introducción e Infraestructura de IA Local

*Especificaciones técnicas, arquitecturas de modelos y requerimientos de despliegue interno*

## 1. Visión General de la IA Generativa

La inteligencia artificial generativa (IA generativa) representa una disciplina del aprendizaje automático orientada a la creación de contenido original —como texto, imágenes, audio, vídeo o código— superando la simple clasificación o análisis de información previa. Mientras que la IA predictiva tradicional se ocupa de estimar eventos específicos (como determinar si un mensaje es spam o anticipar el valor bursátil de una acción), los sistemas generativos aprenden los patrones de grandes volúmenes de datos para crear contenidos totalmente nuevos y coherentes por sí mismos.

## 2. Fundamentos de Funcionamiento

El funcionamiento de la IA generativa moderna se apoya en tres pilares:

1. La arquitectura *Transformer* y los mecanismos de atención:
La mayoría de modelos actuales (como LLaMA, GPT o Qwen) se basan en la arquitectura *Transformer*. A diferencia de los sistemas antiguos que procesaban la información palabra por palabra en orden secuencial, los Transformers evalúan la frase completa de forma simultánea.
¿Cómo funciona la «atención»? Piensa en los mecanismos de atención como un sistema de resaltado dinámico: permiten al modelo determinar qué palabras están conectadas contextualmente entre sí, sin importar la distancia que las separe. Por ejemplo, en la frase *«El banco de madera junto al río estaba mojado, así que no me senté en él»*, el mecanismo de atención vincula inmediatamente *«él»* con *«banco»* y comprende por la palabra *«madera»* que se trata de un asiento y no de una entidad financiera. Esto permite a la IA captar matices complejos, intenciones y relaciones gramaticales en contextos extensos.
1. Entrenamiento masivo y modelado probabilístico:
Durante el preentrenamiento, el modelo analiza terabytes de texto o imágenes. En texto, su tarea básica es la predicción del siguiente elemento (*token*). Si la secuencia es *"El agua hierve a 100 grados..."*, el modelo calcula la distribución de probabilidad de todas las palabras posibles y selecciona la continuación más plausible (generalmente *"Celsius"*).

![Imagen 1](img/01-introduccion-ia-local-img1.jpg)

1. Ajuste fino (*Fine-tuning*) y alineación (SFT y RLHF):
El preentrenamiento le da a la IA una cultura general masiva, pero por sí solo el modelo actuaría como un autocompletador de texto sin filtro. El ajuste fino y la alineación son las etapas clave para transformarlo en un asistente útil y seguro mediante dos pasos principales:
  - SFT (Supervised Fine-Tuning - Ajuste Fino Supervisado): Es equivalente a la etapa escolar. Al modelo se le entregan miles de ejemplos guiados en formato de pregunta y respuesta ideal (*«¿Cómo hago un bizcocho?» → «Aquí tienes la receta paso a paso...»*). Así aprende la estructura de un diálogo, a seguir instrucciones y a responder directamente al usuario.
  - RLHF (Reinforcement Learning from Human Feedback - Aprendizaje por Refuerzo con Retroalimentación Humana): Funciona como la orientación pedagógica. Evaluadores humanos (o modelos juez) comparan varias opciones de respuesta generadas por la IA y recompensan las que son más amables, precisas, verdaderas y seguras, castigando las que contienen sesgos, datos erróneos o contenido peligroso. Este proceso alinea el comportamiento de la IA con los valores y expectativas humanas.

## 3. Requisitos de Infraestructura Local

Ejecutar un modelo localmente garantiza privacidad absoluta (ningún dato viaja a servidores externos), autonomía sin conexión y ausencia de costes recurrentes de suscripción o API. Los requisitos se dividen en hardware y software:

### 3.1 Hardware Requerido

El cuello de botella principal es la memoria donde reside el modelo durante el cálculo.

| Componente | Función / Impacto Técnico |
| --- | --- |
| VRAM (GPU) / Memoria unificada | Factor crítico. Determina el tamaño máximo del modelo y la tasa de generación de tokens por segundo. |
| GPU dedicada | Aceleradores NVIDIA con soporte CUDA/Tensor Cores. *Alternativa:* Arquitectura Apple Silicon (M2/M3/M4 Pro/Max con 18–36 GB+ de memoria unificada). |
| Memoria RAM System | Si la VRAM es insuficiente, la ejecución recurre a RAM (CPU inference), degradando notablemente el rendimiento. |
| Almacenamiento NVMe | Modelos cuantizados (4 GB a 40 GB cada uno). Alta velocidad de lectura requerida para inicialización de pesas. |
| Procesador (CPU) | Encargado de la orquestación del sistema y preparación de tensores. |

### 3.2 Conceptos Clave de Modelos

- Modelo (LLM): Es la red neuronal ya entrenada con un gran volumen de datos (por ejemplo, Llama, Mistral o Qwen). Actúa como el «cerebro» que procesa la información y genera las respuestas.
- Cantidad de parámetros: Representa el tamaño y capacidad de la red neuronal, expresado habitualmente en miles de millones (por ejemplo, 7B, 8B o 70B). A mayor número de parámetros, mayor suele ser su razonamiento y precisión, pero también aumentan los requisitos de memoria VRAM y potencia de cómputo.
- Cuantización (formato GGUF / EXL2): Proceso de compresión que reduce la precisión de los pesos del modelo (por ejemplo, de 16 bits a 4 bits o 8 bits). Un modelo 8B sin cuantizar requiere ~16 GB de VRAM, mientras que cuantizado a 4 bits (Q4_K_M) se reduce a ~4,5–5 GB manteniendo una precisión casi idéntica, lo que permite ejecutarlo en GPUs domésticas.

Motor de inferencia / Gestor de ejecución: Es el software encargado de cargar los archivos del modelo en la memoria (VRAM), realizar los cálculos matemáticos necesarios para generar cada token y ofrecer una vía de comunicación (como un servidor o API) para interactuar con él.

### 3.3 Software y Herramientas de Despliegue

No hace falta programar desde cero; hoy existen entornos sencillos para descargar y chatear con modelos:

- Gestores de ejecución (Backends):
  - Ollama: El estándar más popular y ligero. Se instala con un instalador y permite descargar modelos desde la terminal con comandos directos como ollama run llama3.2 o ollama run mistral.
  - LM Studio: Aplicación de escritorio visual (Windows, macOS, Linux) que incluye buscador integrado de modelos desde Hugging Face, selector de cuantización y chat interactivo.
  - llama.cpp: El motor en C++ de alto rendimiento sobre el que funcionan muchas de estas herramientas.
- Interfaces de usuario (Frontend):
  - Open WebUI: Una interfaz web idéntica a ChatGPT que se conecta al motor y permite gestionar documentos (RAG), historiales y múltiples usuarios.
  - AnythingLLM: Excelente para conectar el modelo a tus propios PDFs o bases de datos locales.

## 4. Evaluación y Pruebas Internas

Se han realizado pruebas con diversos gestores de inferencia como Ollama, vLLM y SGLang, quedando pendiente la evaluación de LMDeploy. Se observa que Ollama destaca por su velocidad en entornos monousuario, mientras que opciones como vLLM o SGLang están optimizadas para producción y soportan concurrencia de peticiones multiusuario.

Como solución de interfaz de usuario (Frontend), la opción más idónea evaluada es Open WebUI. Proporciona una experiencia similar a ChatGPT, incorporando soporte para control de acceso, gestión de perfiles de usuario y configuración de prompts de sistema personalizados (ej. comportamiento tutorial sin resolución directa).

Se recomienda establecer una batería de pruebas técnicas (resúmenes de especificaciones, generación de scripts de automatización, código en Python, etc.) para medir la precisión y tiempos de respuesta de cada modelo.
