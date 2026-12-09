# Estabilización — fase 10A

CI separa sintaxis/pruebas unitarias y carga CLI/WPF, con límites de tiempo. La distribución exige ambos trabajos exitosos y su propio ensayo de instalación/desinstalación. No se publica un EXE por omitir pruebas.

Las pruebas sintéticas registran inicio por fase y un transcript con posición y stack de errores. El artefacto de diagnóstico usa solo fixtures. No ejecutar con datos de producción.

Correcciones de revisión estática:
- Inventario API: conservar colecciones vacías como arrays vacíos; rechazar estructuras nulas o no compatibles. Las rutas reales y paginación requieren validación.
- Planificación: una lista de evidencias avanzada vacía, incompleta o duplicada no satisface los prerrequisitos.
- Rutas: ignorar aristas válidas que excedan el objetivo, sin inferir nuevas transiciones. El catálogo distribuido continúa sin rutas confirmadas.
- Persistencia: vaciar el buffer del archivo temporal a disco antes de renombrar. No constituye garantía ante cualquier fallo de almacenamiento.
- La compilación identifica ISCC local y registra versión. No descarga compiladores.

## Interpretación
Consultar Actions del commit exacto. Si unit falla, descargar unit-test-diagnostics cuando esté disponible, identificar la última línea START y revisar mensaje/stack. El job smoke puede terminar independientemente. Distribution se ejecuta solo si ambos pasan. Las ejecuciones anteriores sin resultado final y logs no disponibles no equivalen a un fallo identificado ni a una aprobación.

Pendiente confirmar resultados de Windows, disponibilidad de Inno Setup y ensayo real del EXE. No se certifica Milestone ni se cambia el bloqueo de producción.

## Corrección 10A.2
Las ejecuciones 29 y 30 aprobaron sintaxis, inicio CLI/WPF y fases unitarias 01–04; se agotaron 8 minutos en fase 05. La distribución no se ejecutó. La revisión encontró una colisión de ámbito dinámico: el helper de bloqueo usaba Action para el scriptblock y la transición usaba Action para su nombre. Se separan nombres y se pasa un objeto de transición explícito al callback, evitando que el diario serialice un scriptblock. Se verifica tipo de evento, se añade un caso de regresión de ida/vuelta JSON y se instrumenta cada transición. Pendiente confirmar la hipótesis y el resultado completo en Windows. No se desactivan pruebas ni bloqueos.

## 10C — corrección de arranque 0.9.1
La distribución 0.9.0 pasó pruebas sintéticas, carga e instalación, pero un operador reportó que el acceso directo desaparecía inmediatamente. Se verificó que los accesos directos invocaban PowerShell sin mantener la salida de errores. Ahora apuntan a lanzadores CMD nativos de 64 bits que conservan el error, con modo SmokeTest sin pausa para CI. Se agregan comprobaciones de destino, argumentos y carpeta de trabajo de accesos directos instalados y de ambos lanzadores. No se cambia la política de ejecución. Pendiente validar el diagnóstico y el inicio en el equipo del operador.
