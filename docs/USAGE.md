# Guía inicial (fase 07)

1. Descargar el código de la rama de desarrollo y copiarlo al equipo A.
2. Abrir Windows PowerShell 5.1 de 64 bits como administrador y ejecutar Start-Migration.ps1.
3. Seleccionar inventario de origen; conservar la ruta de salida.
4. Repetir en B seleccionando destino. No se detienen servicios.
5. Transferir ambos perfiles mediante un canal autorizado y seleccionar la opción de planificación.
6. Seleccionar el tipo de operación y proporcionar rutas de instaladores originales; para actualización, también el nuevo.
7. Revisar el JSON generado. Todos los planes están bloqueados para ejecución en esta fase.

El inventario local no incluye cámaras, retención real, base SQL remota ni secretos. Un resultado parcial conserva los errores por sonda. IIS no instalado puede aparecer como sonda no disponible. No compartir perfiles sin revisión. Usar opción 4 para agregar metadatos SQL y topología XProtect; consultar [diagnóstico avanzado](ADVANCED-INVENTORY.md). Para respaldar usar opción 5 y seguir [guía de respaldos](BACKUP.md); para verificar el paquete usar opción 6. No utilizar para una migración real sin pruebas de restauración y aprobación técnica.

Opciones 7 y 8: preparación de B y ensayo SQL en un tercer host, respectivamente. Ver [guía de destino](DESTINATION.md). No ejecutar ensayo en A o B.

Opción 9: crear o reabrir un flujo persistente de preparación o simulación desde migration-plan.json. Consultar [coordinación](WORKFLOW.md). Las operaciones externas siguen siendo independientes; las etapas productivas permanecen bloqueadas.

Opción 10: evaluación de versiones e instaladores para actualización. Ver [compatibilidad](UPGRADE.md). No permite ejecutar actualizaciones.

Opción 11: evaluar intercambio de funciones con inventarios avanzados, GUIDs confirmados y comparación antes/después. Ver [intercambio](ROLE-SWAP.md). No ejecuta cambios ni autoriza retiro del grabador B.

## Interfaz gráfica
En Desktop Experience ejecutar Start-Desktop.cmd. Seleccionar carpeta local protegida, completar Inventario, Plan, Respaldos, Preparación y Seguimiento. Las funciones de respaldo, ensayo SQL, API avanzada, revisión de flujo, actualización e intercambio mantienen entradas manuales por consola. Consultar [DESKTOP.md](DESKTOP.md). Server Core conserva el CLI.

Opciones 12 y 13: expediente integrado y descubrimiento de argumentos en laboratorio. Ver [INTEGRATION.md](INTEGRATION.md). Usar el menú CLI; no se certifica una migración real.

Opciones 14–16: comparar copia XML, instalar en VM desechable y observar estado tras posible reinicio. Ver [INSTALLATION.md](INSTALLATION.md). Nunca ejecutar opción 15 en A/B.

Opciones 17–18: restauración de configuración SQL y comparación posterior en laboratorio. Ver [MANAGEMENT-RESTORE.md](MANAGEMENT-RESTORE.md). No usar opción 17 en A/B.

Opciones 19–21: ensayo de actualización (bloqueado mientras no haya ruta documentada), observación y evaluación de lote. Ver [UPGRADE-REHEARSAL.md](UPGRADE-REHEARSAL.md).

Opción 22: crear/reabrir asistente de ensayo de migración en la misma versión, exclusivamente en VM desechable. Ver [LAB-COORDINATOR.md](LAB-COORDINATOR.md). En escritorio, pestaña Laboratorio para abrir el asistente o consultar progreso.

## Distribución 0.9.0 preliminar
Consultar [DISTRIBUTION.md](DISTRIBUTION.md) para ZIP/EXE, requisitos y compilación, y [VALIDATION-CHECKLIST.md](VALIDATION-CHECKLIST.md) antes de ensayar. Las comprobaciones de CI no certifican operaciones de migración.
