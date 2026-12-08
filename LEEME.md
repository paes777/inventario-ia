# Inventario IA

App Android: grabas un video del lugar, Gemini reconoce cada objeto y tú solo marcas
**Bueno / Regular / Malo**. Después exportas a **PDF** o **Word**.

## Descargar el APK

Pestaña **Actions** → la ejecución más reciente con ✅ → abajo, en *Artifacts*,
descarga **inventario-ia-apk**. Es un .zip con `app-release.apk` adentro.
Pásalo al teléfono, ábrelo y permite "instalar apps de origen desconocido".

## Qué hace (versión 1)

- **Lugares**: sala, oficina, bodega… Cada lugar guarda su historial de inventarios.
- **Grabar o elegir un video**: se sube a Gemini, que lo ve completo y cuenta cada objeto
  una sola vez, agrupando los iguales ("Silla negra x6").
- **Foto de cada objeto**: la app recorta automáticamente el cuadro del video donde mejor se ve.
- **Revisión rápida**: tres botones por objeto, sugerencia de estado de la IA, filtro
  "Solo pendientes", "Marcar pendientes como Bueno", editar, borrar o agregar a mano.
- **Varios videos por inventario**: si faltó una zona, grabas otro y se suma a la lista.
- **Repetir inventario sin grabar**: un inventario nuevo puede partir de la lista anterior,
  y solo revisas los estados.
- **Exportar**: PDF y Word con fotos, resumen por estado y espacio para firmas.
- **Ajustes**: clave de Gemini, modelo, responsable por defecto, instrucciones extra para la IA.

## Clave de Gemini

La suscripción Gemini Pro es para la app de chat. Esta app usa la **API de Gemini**,
que necesita su propia clave (tiene nivel gratuito):

1. Entra a <https://aistudio.google.com/apikey> con tu cuenta de Google.
2. "Create API key" y cópiala.
3. En la app: ⚙️ Ajustes → pega la clave → **Probar clave** → Guardar.

La clave se guarda solo en tu teléfono; no está en este repositorio.

## Consejos para grabar

- Recorre despacio, girando de a poco. Buena luz.
- Acércate a lo pequeño o a lo que tiene marca o número de serie.
- 30 segundos a 3 minutos por lugar. Para espacios grandes, varios videos.

## Estructura del código

```
lib/                     app Flutter (pantallas, base de datos, Gemini, PDF y Word)
plataforma/              código Android que recorta fotos del video
scripts/                 arma la carpeta android/ antes de compilar
.github/workflows/       compilación automática del APK
```
