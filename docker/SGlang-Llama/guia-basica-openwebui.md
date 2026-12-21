# Uso básico de Open WebUI

Esta guía resume el uso básico de Open WebUI en el despliegue SGLang/Llama: pantalla de inicio, funcionamiento del chat, menú de administración, creación e importación de usuarios por CSV, configuración de la búsqueda web mediante SearXNG, subida de archivos para chat o RAG y modificación de los parámetros de un modelo.

> Las rutas y nombres de los menús pueden variar ligeramente entre versiones. En este despliegue, Open WebUI está publicado habitualmente en `http://<servidor>:3000`. La interfaz de este servidor debe configurarse en español desde **Menú de usuario > Ajustes > General > Idioma > Spanish (Español)**.

## 1. Acceso y permisos

Para administrar usuarios y configuración de sistema se debe iniciar sesión con una cuenta con rol **admin**.

En Open WebUI:

1. Abre la dirección del servidor.
2. Inicia sesión con una cuenta administradora.
3. Para operaciones de administración, abre el menú de usuario y entra en **Panel de Administración**, o accede directamente a `/admin`.

Las cuentas normales pueden usar el chat y los recursos a los que tengan permiso, pero no pueden crear usuarios ni cambiar la configuración global.

## 2. Ventana de inicio

La página principal es el espacio de chat. Desde ella se puede iniciar una conversación con el modelo seleccionado y acceder a las principales áreas de la aplicación.

![Pantalla de inicio y chat de Open WebUI](./img/openwebui-inicio-chat.png)

Los elementos principales son:

- **Nuevo Chat:** abre una conversación nueva.
- **Buscar:** permite localizar chats existentes.
- **Notas:** abre el apartado de notas, si está disponible.
- **Espacio de Trabajo:** permite administrar Modelos, Conocimiento, Prompts, Habilidades y Herramientas.
- **Barra lateral:** muestra carpetas y el historial de conversaciones, agrupado por fechas.
- **Selector de modelo:** muestra el modelo activo y permite elegir uno disponible.
- **Caja de mensaje:** es el área donde se escribe la solicitud.
- **Más:** abre opciones adicionales, que pueden incluir adjuntos y funciones disponibles.
- **Integraciones:** permite acceder a herramientas o integraciones habilitadas.
- **Entrada de Voz / Modo de Voz:** inicia entrada o interacción por voz cuando está configurada.
- **Chat Temporal:** crea una conversación que no debe conservarse como chat normal, según la configuración disponible.
- **Controles:** abre parámetros o controles de la conversación.
- **Menú de usuario:** ofrece ajustes personales, cuenta y, para administradores, acceso a administración.

Los nombres y opciones disponibles pueden depender de los permisos de la cuenta y de la versión instalada.

## 3. Uso básico del chat

Para comenzar una conversación:

1. Pulsa **Nuevo Chat** o abre la página principal.
2. Comprueba el modelo seleccionado; el despliegue muestra, por ejemplo, `gemma-4-chat`.
3. Escribe la pregunta o instrucción en la caja de texto inferior.
4. Envía el mensaje con el botón de enviar o la tecla indicada por la interfaz.
5. Espera la respuesta y continúa el diálogo. El contexto puede conservarse dentro de la conversación activa.

Opciones básicas:

- **Cambiar de modelo:** utiliza el selector del modelo y elige uno disponible.
- **Adjuntar archivos:** usa **Más** o el botón de adjuntos y selecciona el documento que quieras añadir.
- **Usar búsqueda web:** activa la opción o integración de búsqueda web cuando esté disponible y formular una petición que requiera información actualizada.
- **Usar Conocimiento/RAG:** abre o selecciona una colección a la que tengas acceso y formula una pregunta basada en sus documentos.
- **Editar o regenerar:** utiliza los controles asociados a un mensaje para editarlo o solicitar otra respuesta.
- **Copiar la respuesta:** usa el botón de copiar del mensaje.
- **Archivar o eliminar:** usa el menú del chat en la barra lateral, según los permisos y opciones disponibles.
- **Chat temporal:** activa esta modalidad cuando no quieras que la conversación se conserve como un chat normal.

Es recomendable indicar el objetivo, el formato esperado y los datos relevantes en la misma solicitud. Por ejemplo: “Resume este documento en diez puntos y señala los requisitos que deben verificarse”.

## 4. Menú de administración

El menú de administración está disponible para cuentas con rol **Administrador**. Se puede abrir desde el menú de usuario o entrando en `/admin`.

![Panel de administración de Open WebUI](./img/openwebui-administracion.png)

Las áreas principales visibles en este despliegue son:

- **Usuarios:** gestión de cuentas, roles y grupos.
- **Evaluaciones:** configuración y revisión de evaluaciones, cuando esté habilitada.
- **Funciones:** administración de funciones disponibles en la instalación.
- **Ajustes:** configuración global de general, autenticación, conexiones, modelos, interfaz, integraciones, documentos y búsqueda web.

Dentro de **Usuarios** hay, habitualmente:

- **Vista General:** listado de usuarios, creación de cuentas y modificación de roles o estado.
- **Grupos:** creación y administración de grupos y permisos.

Las opciones globales afectan a varios usuarios o a toda la instalación. Solo una cuenta administradora debe cambiarlas y conviene comprobar el resultado antes de aplicarlas de forma general.

## 5. Creación e importación de usuarios

En **Panel de Administración > Usuarios > Vista General** se muestran las cuentas existentes y el botón **Añadir Usuario**.

![Administración de usuarios en Open WebUI](./img/openwebui-usuarios.png)

### 5.1 Crear un usuario individual

1. Entra en **Panel de Administración**.
2. Abre **Usuarios** y selecciona **Vista General**.
3. Pulsa **Añadir Usuario** y deja seleccionada la pestaña por defecto.
4. Introduce los 4 campos:
   - **Rol:** **Usuario** (`user`) para una cuenta estándar, **Administrador** (`admin`) únicamente para administración o **Pendiente** (`pending`).
   - **Nombre:** nombre completo del usuario.
   - **Dirección de correo electrónico:** correo único y con formato válido.
   - **Contraseña:** contraseña inicial.
5. Confirma la creación con **Guardar**.
6. Comprueba que el usuario aparece en la lista. Para cambiar el rol posteriormente, pulsa directamente sobre el botón del rol en la fila del usuario.

### 5.2 Importar usuarios en lote con un archivo CSV

1. En **Panel de Administración > Usuarios > Vista General**, pulsa **Añadir Usuario**.
2. Dentro del modal, cambia a la pestaña **Importar**.
3. Si necesitas la plantilla vacía oficial, descárgala desde el enlace del propio modal o en `http://<servidor>:3000/static/user-import.csv`.
4. Prepara un archivo `.csv` codificado en **UTF-8**, separado por **comas (`,`)** y con exactamente **4 columnas en este orden**:

   ```csv
   Name,Email,Password,Role
   Ana García,agarcia@centro.example,ClaveInicial123,user
   Luis Pérez,lperez@centro.example,ClaveInicial123,user
   Profesor Admin,profesor@centro.example,ClaveSegura456,admin
   ```

5. Pulsa **Haz clic aquí para seleccionar un archivo CSV**, elige el fichero `.csv` preparado y pulsa **Guardar**.

Notas para evitar errores en la importación:

- **Separador de comas (`,`):** si generas el archivo con Excel en español, suele exportarlo con punto y coma (`;`). Ábrelo en un editor de texto plano (por ejemplo VS Code) y comprueba que use `,` y codificación **UTF-8**.
- **Roles válidos:** deben ir en minúsculas: `user`, `admin` o `pending`.
- **Correos únicos:** Open WebUI valida el formato de correo y rechaza direcciones ya existentes en la base de datos.
- **Grupos y permisos:** tras importar las cuentas, puedes organizarlas en **Panel de Administración > Usuarios > Grupos** para gestionar el acceso a modelos o bases de conocimiento por aula o equipo.

### 5.3 Buenas prácticas

- No compartas una única cuenta entre varias personas.
- Usa contraseñas robustas y entrega la contraseña por un canal seguro.
- Asigna el rol **Admin** solo a usuarios que deban administrar el sistema.
- Para usuarios invitados o temporales, desactiva o elimina la cuenta cuando deje de necesitarse.
- Si los registros o el acceso deben estar centralizados, configura un proveedor de autenticación compatible (por ejemplo LDAP/OIDC) en lugar de crear cuentas manualmente.

## 6. Configuración de la búsqueda web

Este despliegue usa SearXNG como motor privado. La configuración del contenedor está definida en `docker-compose.yml`:

```yaml
- ENABLE_WEB_SEARCH=True
- WEB_SEARCH_ENGINE=searxng
- SEARXNG_QUERY_URL=http://searxng:8080/search?q=<query>
- WEB_SEARCH_RESULT_COUNT=5
- WEB_SEARCH_CONCURRENT_REQUESTS=10
```

SearXNG debe estar resoluble dentro de la red de Docker con el nombre `searxng`, y el formato `json` debe estar habilitado en `searxng/settings.yml`.

Para comprobar o configurar el valor desde la interfaz:

1. Entra en **Panel de Administración**.
2. Abre el menú de ajustes de administrador.
3. Selecciona **Ajustes > Búsqueda Web**.
4. Activa **Búsqueda Web**.
5. En **Motor Búsqueda Web**, elige **searxng**.
6. En **SearXNG Query URL**, configura:

   ```text
   http://searxng:8080/search?q=<query>
   ```

7. Mantén la configuración de idioma que corresponda; `all` permite búsquedas sin restringir el idioma.
8. Comprueba `Search Result Count` (por ejemplo, `5`) y `Concurrent Requests` (por ejemplo, `10`) según los recursos disponibles.
9. Pulsa **Guardar**.

![Configuración de búsqueda web con SearXNG](./img/openwebui-busqueda-web.png)

En una conversación, activa la búsqueda web desde los controles disponibles en el chat o mediante la opción de herramientas integrada. El resultado puede variar con la versión de Open WebUI.

### Comprobación

1. Reinicia o recrea los servicios si cambiaste las variables de entorno:

   ```bash
   cd ~/SGlang-llama
   docker compose up -d --no-deps searxng open-webui
   ```

2. Desde el servidor, prueba SearXNG:

   ```bash
   curl "http://localhost:8080/search?q=open+webui&format=json"
   ```

   Nota: el puerto publicado de SearXNG puede diferir o no estar expuesto; si no está disponible desde el host, ejecuta la prueba dentro de la red Docker o contra `http://searxng:8080/search?q=open+webui&format=json` desde un contenedor adecuado.

3. Haz una consulta de prueba desde Open WebUI con la búsqueda web activada.

Si no aparecen resultados:

- Comprueba que `searxng` y `open-webui` están en ejecución.
- Comprueba que la URL interna es accesible desde el contenedor `open-webui`.
- Verifica que SearXNG permite el formato `json`.
- Revisa los registros:

  ```bash
  docker logs searxng
  docker logs open-webui
  ```

- Si Open WebUI ya tiene valores persistentes en base de datos, puede ignorar las variables de entorno. Ajusta la configuración desde **Panel de Administración > Ajustes > Búsqueda Web** o elimina las claves persistentes correspondientes antes de recrear el contenedor, siguiendo el procedimiento de mantenimiento autorizado.

## 7. Subida de archivos

Open WebUI permite subir archivos a una conversación y también añadirlos a una colección de Conocimiento para RAG.

### 7.1 Adjuntar un archivo a un chat

1. Abre **New Chat**.
2. Pulsa el botón de adjuntos o el icono **+** situado junto al cuadro de mensaje.
3. Selecciona uno o varios archivos admitidos (por ejemplo PDF, texto u otros formatos soportados por la instalación).
4. Espera a que finalice la carga/procesamiento.
5. Escribe una pregunta que haga referencia al contenido adjunto.

El comportamiento concreto depende del modelo y de si la conversación permite análisis de documentos o herramientas de archivos. Para documentos grandes, comprueba el estado de procesamiento y no reinicies Open WebUI mientras el archivo esté pendiente.

### 7.2 Crear una colección y subir archivos a Conocimiento

1. Abre **Espacio de Trabajo > Conocimiento**.
2. Pulsa **Crear Conocimiento** o la opción equivalente.
3. Introduce nombre, descripción y permisos de acceso.
4. Abre la colección y pulsa **Añadir Contenido**.
5. Selecciona el archivo o archivos desde el diálogo de carga.
6. Espera a que aparezcan como procesados o disponibles.

![Colección de Conocimiento y subida de contenido](./img/openwebui-conocimiento.png)

La colección puede utilizarse después en un modelo o conversación cuando esté habilitada la búsqueda sobre Conocimiento/RAG y el usuario tenga permiso de acceso.

### 7.3 Consideraciones de uso

- Los archivos se almacenan en el volumen persistente `open-webui-data`.
- Para RAG se utiliza Qdrant y el modelo de embeddings configurado en el contenedor.
- Los PDF grandes pueden tardar debido al procesamiento con `BAAI/bge-m3`.
- No reinicies `open-webui` mientras existan documentos en estado `pending`.
- Limita o controla el tamaño de los archivos si el servidor tiene poca memoria o disco.
- Revisa los permisos de Conocimiento: una colección privada no estará disponible para usuarios no autorizados.
- Haz copias de seguridad de `open-webui-data`, `postgres-data` y `qdrant-data`.

## 8. Modificación de los parámetros de un modelo

En Open WebUI existen **tres niveles** desde los que puedes ajustar el comportamiento y los parámetros de un modelo:

- **Modelo base (global):** desde **Administración > Ajustes > Modelos**. Los cambios afectan a todos los usuarios que utilicen ese modelo y solo puede realizarlos una cuenta con rol **Administrador**.
- **Modelo personalizado / preajuste:** desde **Espacio de Trabajo > Modelos > Crear**. Permite crear variantes reutilizables con su propio prompt, parámetros y colecciones de Conocimiento sin alterar el modelo base.
- **Conversación concreta (temporal):** desde el botón **Controles** en la barra superior del chat. Solo se aplica a la conversación activa.

### 8.1 Editar los parámetros de un modelo base

1. Inicia sesión con una cuenta administradora y entra en **Menú de usuario > Administración > Ajustes** (o accede directamente a `http://<servidor>:3000/admin/settings/models`).
2. En el menú lateral del diálogo de ajustes, dentro de **Administrador > IA**, selecciona **Modelos**.
3. Localiza el modelo que quieras modificar (por ejemplo, `gemma-4-chat`) y pulsa el botón **Editar** (icono de lápiz). *(Si quieres configurar valores globales por defecto para todos los modelos, usa **Valores Predeterminados del Modelo > Configurar** en la parte superior de la lista.)*
4. En el bloque **Paráms Modelo**:
   - Define o ajusta el **Prompt del sistema** si deseas instrucciones permanentes para ese modelo.
   - Pulsa **Mostrar** junto a **Parámetros Avanzados** para desplegar la lista de parámetros.
5. Cada parámetro aparece inicialmente con el botón **Predeterminado** (utiliza el valor por defecto del servidor de inferencia). Pulsa **Predeterminado** junto al parámetro que quieras cambiar e introduce el valor deseado.
6. Si necesitas enviar un parámetro adicional compatible con la API que no figure en la lista, pulsa **+ Añadir Parámetro Personalizado**.
7. Si lo necesitas, en la misma pantalla puedes ajustar también el **Acceso** (`Público` / `Privado`), **Conocimiento**, **Herramientas**, **Capacidades** y **Características Predeterminadas**.
8. Baja hasta el final del formulario y pulsa **Guardar y Actualizar**.

![Modificación de parámetros de un modelo en Open WebUI](./img/openwebui-parametros-modelo.png)

### 8.2 Parámetros avanzados más habituales

- **Temperatura:** controla la aleatoriedad de las respuestas (valores bajos como `0.0–0.3` dan respuestas más deterministas y precisas; valores mayores como `0.7–1.0` aumentan la variedad y creatividad).
- **`top_p`, `top_k` y `min_p`:** limitan el conjunto de tokens candidatos en el muestreo. Conviene ajustar solo **Temperatura** o `top_p` a la vez salvo necesidad específica.
- **`max_tokens`:** limita el número máximo de tokens que puede generar cada respuesta.
- **Semilla:** valor numérico para favorecer respuestas reproducibles cuando el motor lo soporta.
- **Secuencia de Parada:** texto o secuencia que detiene la generación en cuanto aparece.
- **`frequency_penalty`, `presence_penalty` y `repeat_penalty`:** penalizan la repetición de términos o ideas.
- **Esfuerzo del Razonamiento:** ajusta la profundidad del razonamiento en modelos que admiten este control.
- **Transmisión Directa de la Respuesta del Chat:** activa o desactiva la respuesta progresiva (*streaming*).
- **Umbral de Compactación de Contexto** y **Modo de Llamada a Funciones (Herramientas):** controlan la compactación de conversaciones largas y el modo de invocación de herramientas.

> **Nota sobre parámetros `(Ollama)`:** los parámetros etiquetados con `(Ollama)` (como `num_ctx (Ollama)`, `num_gpu (Ollama)`, `keep_alive (Ollama)`, `think (Ollama)` o `format (Ollama)`) son específicos de Ollama y no aplican en este despliegue con SGLang/LiteLLM; el tamaño máximo de contexto y los recursos de GPU se configuran en `docker-compose.yml`.

### 8.3 Ajustes temporales por chat y modelos personalizados

- **Controles del chat:** en cualquier conversación, pulsa **Controles** (arriba a la derecha, junto a **Chat Temporal**) para abrir el panel lateral con **Válvulas**, **Prompt del sistema** y **Parámetros Avanzados** aplicables únicamente a esa conversación.
- **Modelos personalizados:** en **Espacio de Trabajo > Modelos > Crear** puedes definir perfiles derivados de un modelo base con su propio prompt del sistema, parámetros y bases de **Conocimiento** asociadas (por ejemplo, un asistente técnico con temperatura baja o un asistente conectado a una colección RAG concreta).

## 9. Comprobación rápida

Antes de dar por finalizada la configuración:

- [ ] Un usuario administrativo puede iniciar sesión.
- [ ] Se puede crear una cuenta estándar con **Añadir Usuario**.
- [ ] (Opcional) Si se usa importación masiva, el archivo CSV tiene el formato `Name,Email,Password,Role` y crea las cuentas correctamente.
- [ ] La cuenta creada puede iniciar sesión con sus permisos.
- [ ] **Búsqueda Web** está activada y usa `searxng`.
- [ ] La URL interna de SearXNG es `http://searxng:8080/search?q=<query>`.
- [ ] Una consulta web devuelve resultados.
- [ ] Se puede adjuntar un archivo a un chat.
- [ ] Se puede crear o acceder a una colección de Conocimiento.
- [ ] Un archivo subido a Conocimiento queda disponible para RAG.
- [ ] Se pueden abrir, modificar y guardar los parámetros de un modelo en **Administración > Ajustes > Modelos** (y probar ajustes puntuales desde **Controles** en un chat).

## Referencias internas

- `docker-compose.yml`: variables y volúmenes de Open WebUI y SearXNG.
- `searxng/settings.yml`: configuración del metabuscador.
- `despliegue-stack-ia-produccion.md`: despliegue completo del stack y notas de operación.
