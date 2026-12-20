# Despliegue llama.cpp con Gemma y Open WebUI

Este despliegue ofrece:

- **Autocompletado:** Qwen2.5-Coder 1.5B, cuantizado `Q4_K_M`.
- **Chat:** Gemma 4 26B-A4B, cuantizado `IQ3_XXS`.
- **Interfaz web:** Open WebUI.
- **API compatible con OpenAI:** disponible en los puertos `3002` y `3003`.

## Recursos y configuración

El servidor utiliza una NVIDIA RTX 5070 Ti con 16 GB de VRAM. La carga normal
consume aproximadamente 12.9 GB y deja unos 3 GB libres.

| Servicio | Puerto | Modelo | Contexto | Concurrencia |
| --- | --- | --- | --- | --- |
| `autocomplete` | `3002` | Qwen2.5-Coder 1.5B | 4096 tokens | 1 |
| `gemma` | `3003` | Gemma 4 26B-A4B | 8192 tokens | 1 |
| `open-webui` | `3001` | Conecta con Gemma | - | - |

Gemma usa caché KV `Q4_0`, Flash Attention y todas las capas en GPU. El
autocompletado usa el mismo backend CUDA 13 de llama.cpp.

## Requisitos

- Docker con Compose.
- NVIDIA Container Toolkit.
- Los archivos GGUF en `/srv/ai-models/gguf`:
  - `Qwen2.5-Coder-1.5B-Instruct-Q4_K_M.gguf`
  - `gemma-4-26B-A4B-it-UD-IQ3_XXS.gguf`
- El volumen externo `sglang_openwebui_sglang_storage` para conservar datos de
  Open WebUI.

## Arranque y comprobación

```bash
cd /home/usuario/llama-cpp
docker compose up -d
docker compose ps
docker compose logs -f
```

Comprobaciones rápidas:

```bash
curl http://172.16.0.20:3002/v1/models
curl http://172.16.0.20:3003/v1/models
curl http://172.16.0.20:3001/api/config
```

Open WebUI está disponible en `http://172.16.0.20:3001`.

## Uso desde Continue en VS Code

Instala la extensión **Continue** y crea o edita el archivo de configuración:

- Usuario: `~/.continue/config.yaml`
- Espacio de trabajo: `.continue/config.yaml`

Ejemplo para usar Gemma en chat y Qwen Coder en autocompletado:

```yaml
name: Servidor local llama.cpp
version: 1.0.0
schema: v1

models:
  - name: Gemma 4 26B-A4B
    provider: openai
    model: gemma-4-26B-A4B-it
    apiBase: http://172.16.0.20:3003/v1
    apiKey: none
    roles:
      - chat
      - edit
      - apply

  - name: Qwen Coder 1.5B
    provider: openai
    model: /models/Qwen2.5-Coder-1.5B-Instruct-Q4_K_M.gguf
    apiBase: http://172.16.0.20:3002/v1
    apiKey: none
    roles:
      - autocomplete
```

Después:

1. Reinicia VS Code o recarga la ventana.
2. Abre Continue.
3. Selecciona **Gemma 4 26B-A4B** para chat, edición y aplicación.
4. Selecciona **Qwen Coder 1.5B** como modelo de autocompletado.

El nombre del modelo de autocompletado debe coincidir con el identificador
devuelto por:

```bash
curl http://172.16.0.20:3002/v1/models
```

## API directa

Ejemplo de chat:

```bash
curl http://172.16.0.20:3003/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{
    "model": "gemma-4-26B-A4B-it",
    "messages": [{"role": "user", "content": "Hola"}],
    "max_tokens": 512,
    "temperature": 0.2
  }'
```

Ejemplo de autocompletado:

```bash
curl http://172.16.0.20:3002/completion \
  -H "Content-Type: application/json" \
  -d '{
    "prompt": "def fibonacci(n):\n    ",
    "n_predict": 64,
    "temperature": 0.1
  }'
```

## Rendimiento

Una prueba con 30 solicitudes concurrentes obtuvo:

- 30/30 solicitudes exitosas.
- 0 errores y 0 reinicios.
- 20.997 segundos de tiempo total.
- 136.13 tokens/s agregados.
- 12.73 tokens/s de media por petición.
- 8.36 tokens/s de mediana por petición.
- 38.50 tokens/s en el percentil P95.
- Rango por petición: 4.54–51.34 tokens/s.
- 12.9 GB de VRAM usados.

Las solicitudes se procesan en cola porque Gemma tiene un único slot. Para
permitir dos solicitudes simultáneas debe reducirse el contexto por slot a
4096 tokens; con 8192 tokens por solicitud no cabe otra solicitud en la VRAM
disponible.

Velocidad individual de las 30 solicitudes:

| Petición | Tokens/s |
| ---: | ---: |
| 1 | 10.45 |
| 2 | 5.82 |
| 3 | 8.58 |
| 4 | 51.34 |
| 5 | 5.19 |
| 6 | 6.94 |
| 7 | 9.75 |
| 8 | 4.69 |
| 9 | 11.29 |
| 10 | 4.85 |
| 11 | 24.94 |
| 12 | 21.28 |
| 13 | 4.54 |
| 14 | 6.33 |
| 15 | 7.69 |
| 16 | 14.78 |
| 17 | 12.27 |
| 18 | 5.60 |
| 19 | 7.30 |
| 20 | 38.50 |
| 21 | 16.51 |
| 22 | 13.44 |
| 23 | 18.68 |
| 24 | 8.14 |
| 25 | 5.40 |
| 26 | 5.03 |
| 27 | 9.18 |
| 28 | 30.65 |
| 29 | 6.65 |
| 30 | 6.09 |
