# Compatibilidad y actualización (fase 06)

Opción 10: indicar edición, versión origen/objetivo, instaladores y entorno previsto. Si hay ruta documentada de varios saltos, solicita también instaladores intermedios. Genera upgrade-assessment.json sin ejecutar binarios. Los datos de entorno son declarados por el operador y deben contrastarse con inventario de cada host (incluido SQL remoto, clientes y grabadores). No confundir versión del registro, release comercial y build exacto.

El catálogo inicial contiene requisitos de Windows Server, SQL y .NET por release para Professional+ 2024 R2, 2025 R2 y 2026 R2. Otras ediciones y releases se mantienen desconocidos hasta revisar su documentación. No extrapolar requisitos entre ediciones. El catálogo de rutas empieza vacío: las instrucciones genéricas de actualización no prueban que un salto concreto esté soportado. Registrar transición por edición con from, to, status=vendor-documented, source y conditions solo si la fuente oficial confirma ese salto; documentar builds, parches y pruebas en revisión del repositorio. El resolvedor busca caminos por transiciones explícitas; no convierte una ruta documentada en permiso de ejecución.

Antes de actualizar, validar la migración con versión original y realizar un respaldo nuevo. Revisar licencias, SQL, certificados, disponibilidad de failover, FIPS, drivers y plugins. El orden 2026 R2 es una referencia para topologías distribuidas, con condiciones de cifrado y sitios; no asumirlo para todas las versiones. A partir de 2026 R1 los registros históricos del Log Server no se migran automáticamente. Los grabadores antiguos tienen compatibilidad limitada y deben planificarse para igualar la versión de gestión.

Milestone documenta opciones --generateargsfile y --quiet, pero los parámetros de configuración de Arguments.xml se destinan a instalaciones nuevas, no a cambiar parámetros durante una actualización. Este proyecto no ejecuta instaladores ni modifica configuraciones de seguridad; faltan adaptadores probados por edición/build y validación real.

Fuentes:
- https://doc.milestonesys.com/xprotect/xprotect-management-client/2026r2/en/upgrade
- https://doc.milestonesys.com/xprotect/xprotect-management-client/2026r2/en/upgrade-your-xprotect-vms
- https://doc.milestonesys.com/xprotect/xprotect-management-client/2026r2/en/upgrade-requirements-and-considerations
- https://doc.milestonesys.com/xprotect/xprotect-management-client/2026r2/es/installing-silently-through-a-command-line-shell
- Requisitos por edición: enlaces en config/compatibility/catalog.json.
