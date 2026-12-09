# Coordinación y recuperación (fase 05)

## Alcance
El coordinador registra revisiones humanas y ensaya dependencias. No ejecuta módulos de respaldo/restauración por sí mismo, no instala XProtect, no autoriza producción ni revierte operaciones reales. Las opciones 1–8 permanecen disponibles como módulos independientes. El modo Preparación exige evidencias para registrar revisiones y bloquea todos los pasos de producción. El modo Simulación permite recorrer el flujo completo, con estados inequívocos simulated y sin crear aprobación real.

## Uso
1. Generar migration-plan.json mediante opción 3. Crear carpeta protegida local con ACL restrictivas.
2. Opción 9: elegir Preparación o Simulación, indicar plan y carpeta. Anotar la ruta del flujo.
3. Revisar la siguiente etapa. Para preparación, usar los módulos independientes y conservar sus resultados por canal seguro. Para marcar revisado, seleccionar un archivo de evidencia revisado y escribir REVISADO. El coordinador conserva su SHA-256, no copia su contenido ni comprueba la semántica. La atestación no elimina bloqueos técnicos del plan.
4. Salir cuando sea necesario. Tras reiniciar Windows, abrir opción 9 y la misma carpeta en el mismo host coordinador. No distribuir copias para editar en paralelo.
5. Un fallo deja recovery-required. Comparar el estado real, conservar evidencia de recuperación y reconciliar manualmente antes de volver a pending. No repetir acciones externas a ciegas. No restaurar automáticamente una revisión JSON anterior ni borrar archivos.
6. En simulación, running no corresponde a una acción externa; al reabrir, decidir si completar la simulación o registrar interrupción. En preparación no hay estado running.

## Persistencia
Cada transición genera revision-00000000.json y siguientes, por escritura temporal y renombrado sin reemplazar. Se conserva identidad del plan mediante SHA-256, identidad A/B, modo, host, estado por paso, intentos y evento con fecha UTC. Se valida la secuencia de revisiones y sus hashes anteriores. El bloqueo exclusivo de archivo se libera al cerrar el proceso, incluso tras reinicio; revisión esperada impide cambios desde una vista obsoleta. Solo almacenamiento local NTFS protegido recomendado; no sincronizar ni usar shares. No es bitácora firmada ni resistente a un administrador malicioso, ni garantiza durabilidad ante pérdida física de disco. Mantener copias protegidas sin edición concurrente.

## Puntos de recuperación
P0 inventario, P1 paquete de respaldo, P2 validación misma versión, P3 actualización, P4 intercambio de funciones. Son etiquetas de etapas, no snapshots creados por el coordinador. La existencia del respaldo y la posibilidad de revertir requieren verificación independiente.

## Extensión futura
Antes de implementar despacho automático: adaptador certificado con precondiciones, identificación de host, journal antes de efectos, verificación posterior, detección de operaciones ya realizadas y recuperación específica por operación. Un estado running tras interrupción debe bloquear reejecución hasta reconciliar realidad. No agregar una transición que convierta una simulación en ejecución real.
