# miEPG v3.8

**Generador automático de listas de programación XMLTV mediante GitHub Actions.**

miEPG permite combinar múltiples fuentes EPG, seleccionar y renombrar canales, personalizar sus logos y ajustar sus horarios. El resultado es un único archivo XMLTV con todos los canales configurados.

El proceso se ejecuta automáticamente mediante **GitHub Actions**, sin necesidad de mantener un servidor encendido.

## Características principales

- Combina múltiples fuentes EPG en un único archivo XMLTV.
- Admite fuentes XML y XML comprimidos en GZIP.
- Permite seleccionar los canales que quieres incluir.
- Renombra canales y personaliza sus logos.
- Convierte automáticamente todos los horarios a `Europe/Madrid`.
- Aplica automáticamente los cambios de horario de verano e invierno.
- Permite realizar correcciones horarias manuales por canal.
- Añade sufijos a los nombres mediante `variables.txt`.
- Permite conservar programación de días anteriores (Catch-Up).
- Limita la programación disponible de días futuros.
- Elimina programas duplicados y filtra los que quedan fuera del periodo configurado.

---

## 1. Configuración de las fuentes EPG

Edita el archivo `epgs.txt` y añade las URLs de las fuentes EPG que quieras utilizar.

Ejemplo:

```text
https://servidor1.com/epg.xml
https://servidor2.com/epg.xml.gz
https://servidor3.com/guia.xml
```

Se admiten archivos XML normales y comprimidos en GZIP.

**Prioridad de las fuentes:** se procesan siguiendo el orden de `epgs.txt`. Coloca primero la fuente que quieras priorizar cuando haya programación coincidente entre distintas fuentes.

Durante la ejecución se generan archivos `canales_epg1.txt`, `canales_epg2.txt`, etc., con los canales encontrados en cada fuente. Estos listados facilitan la identificación y selección de canales.

## 2. Selección y personalización de canales

Edita `canales.txt` para indicar qué canales quieres incluir y cómo deseas identificarlos en la EPG final.

El formato es:

```text
ID_EPG,NombreLISTA,url_logo,valor_hora
```

Ejemplo:

```text
400000083,HBO
CANAL_USA,Canal USA,https://servidor.com/logo.png,+1
CANAL_UK,Canal UK,,-1
```

### Significado de los campos

| Campo | Descripción |
|---|---|
| `ID_EPG` | Identificador original del canal en la fuente EPG. |
| `NombreLISTA` | Nuevo identificador y nombre del canal en la EPG final. |
| `url_logo` | URL del logo nuevo. Déjalo vacío para conservar el original. |
| `valor_hora` | Corrección horaria manual en horas. |

No introduzcas comas dentro de los campos, ya que se utilizan como separadores.

---

## 3. Conversión automática de horarios a Europe/Madrid

Una de las principales características de miEPG es que **todos los horarios de los canales se convierten automáticamente a la zona horaria `Europe/Madrid`**, independientemente del país de procedencia de la EPG.

Esto significa que puedes combinar fuentes de Estados Unidos, Reino Unido, Francia o cualquier otro país sin tener que calcular manualmente las diferencias horarias.

### ¿Cómo funciona?

El sistema interpreta la fecha y el desplazamiento UTC que proporciona cada programa en su EPG original.

Después realiza estas operaciones:

1. Interpreta la hora original y su desplazamiento UTC.
2. Calcula el instante real de emisión.
3. Aplica la corrección manual configurada en `canales.txt`, si existe.
4. Convierte el resultado a `Europe/Madrid`.
5. Escribe la fecha y el desplazamiento horario correspondientes.

### Ejemplos de conversión automática

**Ejemplo 1: EPG con horario UTC (`+0000`)**

Fecha: 14 de diciembre de 2026.

Hora original:

```xml
<programme start="20261214130914 +0000" stop="20261214140726 +0000">
```

Resultado en España (horario de invierno):

```xml
<programme start="20261214140914 +0100" stop="20261214150726 +0100">
```

**Ejemplo 2: EPG con desplazamiento UTC+5 (`+0500`)**

Hora original:

```xml
<programme start="20261214130914 +0500" stop="20261214140726 +0500">
```

Resultado en España:

```xml
<programme start="20261214090914 +0100" stop="20261214100726 +0100">
```

Como puedes comprobar, miEPG no necesita conocer el país de procedencia de la EPG: utiliza el desplazamiento UTC proporcionado por cada programa.

### Horario de verano e invierno

La conversión utiliza las reglas de la zona horaria `Europe/Madrid`, por lo que se adapta automáticamente a los cambios estacionales.

| Periodo | Zona horaria española | Desplazamiento |
|---|---|---|
| Invierno | CET | `+0100` |
| Verano | CEST | `+0200` |

Por ejemplo, una emisión a las 13:00 UTC se convertirá en:

- Invierno: 14:00 en España.
- Verano: 15:00 en España.

**Nota importante:** para que la conversión automática sea correcta, la EPG de origen debe proporcionar un desplazamiento UTC correcto. En la versión actual, cuando falta el desplazamiento horario, el script interpreta la hora como UTC (`+0000`). Si una fuente proporciona horas locales sin un desplazamiento correcto, puede ser necesaria una corrección manual.

### ¿Y si la conversión automática no es correcta?

Puedes utilizar el campo `valor_hora` de `canales.txt` para aplicar una corrección adicional.

Por ejemplo:

```text
CANAL_USA,Canal USA,,+1
```

En este caso, miEPG adelanta una hora adicional y después convierte el resultado a `Europe/Madrid`.

La corrección manual es un desplazamiento fijo en horas, no una selección de la zona horaria original del canal.

---

## 4. Configuración adicional: variables.txt

El archivo `variables.txt` permite personalizar los nombres de los canales y controlar la cantidad de programación disponible.

### display-name

Añade sufijos adicionales a los nombres de los canales.

Ejemplo:

```text
display-name=HD, FHD, 4K
```

Si el nombre del canal es `HBO`, se generarán estos nombres:

```xml
<display-name>HBO</display-name>
<display-name>HBO HD</display-name>
<display-name>HBO FHD</display-name>
<display-name>HBO 4K</display-name>
```

### dias-pasados

Indica cuántos días de programación anterior quieres conservar.

Ejemplo:

```text
dias-pasados=3
```

miEPG conserva en `epg_acumulado.xml` la programación que ha ido recopilando en ejecuciones anteriores y la recupera en las siguientes ejecuciones, respetando el límite de días configurado.

**Importante: el Catch-Up no se genera de forma instantánea.** La programación pasada se va construyendo progresivamente a medida que miEPG descarga las fuentes EPG en días sucesivos y guarda sus datos en el histórico. Por tanto, al activar `dias-pasados=3` por primera vez, no aparecerán automáticamente tres días de programación anterior que nunca se hayan recopilado. Es necesario que el workflow se ejecute durante los días sucesivos para ir formando ese histórico. La cantidad de programación que se consigue conservar también depende de la información pasada que ofrezcan las fuentes EPG en cada descarga.

**Importante:**

- `dias-pasados=0`: desactiva el sistema de acumulación histórica. No se lee, crea, ni actualiza `epg_acumulado.xml`.
- `dias-pasados` mayor que 0: activa la recuperación y actualización del histórico.

Una vez que el histórico se ha ido formando, permite disponer de programación anterior para servicios compatibles con Catch-Up.

### dias-futuros

Limita la cantidad de días de programación futura.

Ejemplo:

```text
dias-futuros=7
```

En este caso, miEPG conservará la programación hasta el límite futuro de siete días establecido por el script.

### Ejemplo completo de variables.txt

```text
display-name=HD, FHD, 4K
dias-pasados=3
dias-futuros=7
```

## 5. Ejecución automática mediante GitHub Actions

miEPG utiliza GitHub Actions para ejecutar todo el proceso automáticamente.

Por defecto, el workflow está configurado para ejecutarse todos los días a las **13:30, hora peninsular española**.

El horario se puede modificar en:

```text
.github/workflows/miEPG.yml
```

La programación utiliza la zona horaria `Europe/Madrid`, por lo que se adapta automáticamente al horario de verano e invierno.

Ejemplo:

```yaml
on:
  schedule:
    - cron: '30 13 * * *'
      timezone: Europe/Madrid

  workflow_dispatch:
```

También puedes ejecutar el proceso manualmente desde la pestaña **Actions** de GitHub, seleccionando el workflow `miEPG` y pulsando `Run workflow`.

El workflow genera el archivo `miEPG.xml` y lo publica en el repositorio.

---

## 6. Crear tu propio fork

Un fork es una copia independiente de un repositorio de GitHub. Al crear uno, tendrás tu propia versión de miEPG y podrás modificar su configuración sin afectar al repositorio original.

Pasos:

1. Accede al repositorio original.
2. Pulsa el botón **Fork**.
3. Selecciona tu cuenta de GitHub.
4. Espera a que se cree la copia en tu cuenta.

![Ejemplo de creación de un fork](https://raw.githubusercontent.com/davidmuma/miEPG/refs/heads/main/.github/workflows/fork1.png)

### Habilitar GitHub Actions en tu fork

Cuando crees el fork, GitHub puede mantener desactivadas las acciones automáticas por seguridad.

1. Abre tu nuevo repositorio.
2. Accede a la pestaña **Actions**.
3. Pulsa **I understand my workflows, go ahead and enable them**.
4. Entra en **Settings → Actions → General**.
5. Comprueba los permisos del workflow. Para que miEPG pueda publicar los archivos generados, necesita permisos de escritura en el repositorio.

El workflow utiliza `GITHUB_TOKEN` para actualizar los archivos generados.

Una vez habilitado, puedes ejecutar tu primera generación manualmente desde Actions mediante `Run workflow`.

---

## 7. Acceder a tu EPG generada

Cuando el proceso termine correctamente, encontrarás el archivo `miEPG.xml` en la raíz de tu repositorio.

La URL pública tendrá este formato:

```text
https://raw.githubusercontent.com/USUARIO/miEPG/refs/heads/main/miEPG.xml
```

Sustituye `USUARIO` por tu nombre de usuario de GitHub.

Puedes utilizar directamente esta URL en aplicaciones y reproductores compatibles con XMLTV.

---

## 8. Resultado final

Con miEPG tendrás una única guía de programación XMLTV personalizada que combina tus fuentes EPG y permite:

- Elegir los canales que quieres incluir.
- Cambiar nombres y logos.
- Unificar los horarios en `Europe/Madrid`.
- Corregir manualmente los desfases cuando sea necesario.
- Configurar la programación pasada y futura.
- Generar y actualizar automáticamente tu EPG todos los días.

**Repositorio:** [github.com/davidmuma/miEPG](https://github.com/davidmuma/miEPG)

**Documentación:** [GitHub Actions - Workflow syntax](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax)
