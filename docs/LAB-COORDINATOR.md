# Coordinador de ensayo real — fase 09E

## Alcance
El coordinador anterior (opción 9) permanece intacto, con preparación y simulación. La opción 22 añade un flujo separado para ensayar la migración de gestión **de la misma versión** en una única VM desechable, aislada de producción, distinta de A y B. Invoca los módulos reales existentes; no simula sus resultados. No ejecuta la migración A/B, upgrade ni traslado de cámaras. La actualización (opción 19, bloqueada por el catálogo vacío) y lotes (21) siguen independientes. No convertir un ensayo en producción.

## Inicio y pasos
Obtener respaldo de origen y perfil B original, hash de manifiesto y del instalador oficial por canal independiente. Usar carpeta local protegida, VM limpia, snapshot y licencia de ensayo autorizada. Verificar edición/build, red aislada, SQL local, permisos y requisitos de las guías anteriores. Abrir opción 22 o botón de Laboratorio desde la interfaz. Crear ensayo y conservar la ruta. El sistema fija hashes de manifiesto, perfil B e instalador. Las rutas de entrada no deben cambiar. No copiar secretos a informes.

1. Preparar: genera expediente integrado y plan bloqueado.
2. Descubrir: ejecuta únicamente el descubrimiento oficial de argumentos en VM limpia.
3. Instalar: revisar XML manualmente, introducir licencia autorizada y confirmar; usa el resultado de descubrimiento del mismo ensayo.
4. Restaurar: detener servicios manualmente, comprobar instancia local y base desechable; crea respaldo preventivo y restaura Surveillance mediante adaptador 09C.
5. Validar: recuperar contraseña/servicios mediante herramientas oficiales, siempre aislado; obtener inventario avanzado y comparar configuración.

Cada paso exige confirmación explícita. Si retorna el estado esperado, queda pendiente de revisión. Revisar el informe y adjuntar un archivo local de evidencia; se registra su hash, no contenido ni verificación funcional. La revisión final requiere comprobar manualmente los aspectos pendientes de MANAGEMENT-RESTORE.md. El resultado no autoriza producción ni actualización.

## Persistencia y recuperación
Cada etapa crea intent, result y review sin sobrescribir. Un bloqueo de archivo exclusivo impide acciones concurrentes del mismo coordinador y se libera tras el cierre del proceso. Los hashes enlazan configuración, intención, resultado, informe y revisión. No son firmas, no protegen contra un administrador que reescriba todos los archivos. No modificar ni copiar la carpeta para ejecución concurrente. Los módulos mantienen sus propios diarios dentro del ensayo.

Si el proceso termina tras guardar intent, incluso por reinicio, la etapa queda en recovery-required; no se reejecuta. Si el resultado existe y coincide, puede revisarse después de reabrir. Códigos de reinicio de instalador, errores o diferencias de topología requieren reconciliación. El flujo no reata un resultado incompleto ni ejecuta rollback automático. Revisar diarios, servicios, base y snapshot; asegurar que no quede un proceso instalador/SQL activo. Registrar evidencia y abandonar. Para repetir, restaurar VM a estado limpio por procedimiento aprobado y crear un ensayo nuevo. No borrar marcadores. La interfaz ofrece consulta de estado y apertura de consola; la licencia y confirmaciones se mantienen en consola. El porcentaje representa etapas revisadas, no duración ni éxito funcional.

## Interfaz 0.9.3
Descubrimiento e instalación de ensayo están disponibles desde la GUI con confirmaciones independientes. La prevalidación SQL usa WhatIf bajo el bloqueo del coordinador, registra un informe separado sin marcar intención, consumir instalación, crear checkpoint ni cambiar datos. El estado continúa pendiente de restore. La consola permanece para restaurar, con los controles existentes y confirmación de instancia y vinculación real. Las evidencias nuevas enlazan host y servidores A/B; las antiguas sin estos campos requieren ensayo nuevo sobre snapshot limpio. La validación de espacio agrupa tamaños por unidad, pero no certifica espacio adicional de checkpoint ni vinculación de la aplicación.

## 0.9.5
Restore exige preflight revisado, SHA-256, atestación separada de SQL/snapshot y SHA-256. Puede iniciarse desde GUI o consola con confirmación expresa. Preflight antiguo sin identidad de base/instalación no sirve. No certifica vinculación SQL ni éxito funcional; conservar aislamiento y revisar después de cada etapa.
