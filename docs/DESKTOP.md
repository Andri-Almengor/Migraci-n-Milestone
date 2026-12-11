# Guía de escritorio — versión preliminar

## Requisitos
Windows Server con Desktop Experience, Windows PowerShell 5.1 de 64 bits, acceso a WPF y permisos apropiados. Server Core: usar Start-Migration.ps1. No se solicita elevación automática, no se cambia ExecutionPolicy. Si la organización bloquea scripts sin firma, solicitar aprobación por su procedimiento; no desactivar protecciones. El ZIP no está firmado.

## Iniciar
Extraer el paquete completo en una carpeta local confiable. Ejecutar Start-Desktop.cmd o powershell.exe -NoProfile -STA -File .\Start-Desktop.ps1. Crear previamente una carpeta de trabajo local protegida (ACL para operador y, cuando corresponda, servicio SQL). Seleccionarla en el encabezado. No colocar datos de clientes en GitHub.

## Uso
1. Inventario: seleccionar A o B, opcionalmente SQL. Generar perfil; repetir en el otro equipo y transferir por canal seguro. Para API XProtect con token usar botón de consola y opción 4.
2. Plan: seleccionar modalidad, perfiles e instalador original; si se actualiza, también objetivo. Generar propuesta bloqueada.
3. Respaldos: abrir consola para respaldo y CNF manual; revisar requisitos en BACKUP.md. Seleccionar paquete para verificar SHA-256. El ensayo SQL exige un tercer host dedicado; no es una operación para A/B.
4. Preparación: reutilizar paquete y perfil B/instalador original. Consultar compatibilidad y movimiento mediante sus consolas.
5. Seguimiento: crear flujo de preparación o simulación a partir del plan, consultar progreso y abrir consola para registrar pasos. En consola seleccionar abrir flujo existente e indicar su ruta; las rutas de la interfaz no se transfieren a la consola. Cerrar consola antes de iniciar otra acción. Tras reinicio volver a seleccionar carpeta del flujo.

Los botones gráficos ejecutan los módulos existentes en un runspace independiente para no congelar la ventana. El indicador de actividad no es progreso porcentual de una instalación; el porcentaje de seguimiento cuenta etapas revisadas o simuladas. No cerrar a la fuerza una consola SQL. El código de salida de la consola no acredita éxito. Se puede abrir la carpeta del último resultado; revisar JSON con un editor local.

## Distribución
Desde el repositorio ejecutar .\build\New-PortablePackage.ps1 -OutputDirectory D:\Distribucion (carpeta nueva o sin el ZIP previo). Genera ZIP portable y SHA-256. No incluye instaladores de Milestone, backups, perfiles ni licencias. GitHub Actions intenta construir el ZIP después de pruebas y comprobación de carga XAML; no es una publicación certificada ni un instalador EXE. Verificar hash por un canal confiable. No ejecutar en producción sin completar adaptadores y validaciones.

## Pestaña Laboratorio (09E)
Abrir el asistente coordinado desde la consola; consultar la carpeta del ensayo con el botón de estado. El indicador cuenta etapas revisadas, no éxito funcional. Solo un flujo por VM; no ejecutar otras operaciones simultáneamente. No reintentar una etapa interrumpida. Ver [LAB-COORDINATOR.md](LAB-COORDINATOR.md).

## Instalador EXE preliminar (09F)
Inno Setup instala la herramienta en Program Files y crea accesos directos, sin arrancar Milestone ni ejecutar migración. El ZIP y el EXE se generan por CI tras pruebas. No guardar información de clientes dentro del directorio de instalación. El CLI usa LocalAppData por defecto para informes no destructivos; los ensayos y respaldos solicitan carpeta protegida existente. Ver [DISTRIBUTION.md](DISTRIBUTION.md).

Desde 0.9.1, los accesos directos utilizan Start-Desktop.cmd y Start-Console.cmd. Si hay error, se conserva la salida de la consola; en escritorio se muestra también la lista de políticas. El smoke test no necesita interacción. No se desactivan controles de seguridad.

## 0.9.2 — acciones gráficas
Inventario permite indicar API Gateway HTTPS y token en PasswordBox. El token se limpia al iniciar y el SecureString se dispone tras completar el worker. No introducir credenciales en URL ni guardar tokens en informes. Seguimiento permite crear, reabrir y visualizar etapas, iniciar, revisar/completar simulación, registrar fallo/interrupción y reconciliar. La preparación exige archivo de evidencia y texto REVISADO para aprobar/reconciliar. Al cambiar la carpeta se invalidan acciones anteriores. Los estados bloqueados no habilitan acciones. La revisión no autoriza producción. Instalaciones, respaldos SQL y ensayo real siguen en consolas aprobadas. CI ejecuta interacciones WPF con un plan sintético, sin SQL ni XProtect. No es una prueba visual ni de dispositivos reales.

### 0.9.2 — revisión de interacción y evaluaciones
Los campos vacíos se detectan antes de iniciar el worker; los errores de validación del worker se devuelven en un resultado estructurado, sin interpretar excepciones remotas ni mostrar secretos. Preparación incluye formulario de compatibilidad (reutiliza instaladores de Plan, opcionales; para rutas con instaladores intermedios usar consola). El intercambio permite cargar los grabadores por nombre/GUID de perfiles avanzados A y B posterior opcional, seleccionar identidades, proponer histórico y generar informe/CSV. Cambiar perfiles invalida selecciones; se vuelven a comprobar hashes al evaluar. La correspondencia física y la reproducción siguen siendo comprobaciones manuales. No mueve hardware ni permite retiro. Las pruebas WPF incluyen campos vacíos e inexistentes, flujo simulado y evaluación de compatibilidad. Pendiente prueba Windows del nuevo commit.

### 10C.3 — laboratorio gráfico
Crear ensayo con paquete y perfil B/EXE original, hashes confiables y ENSAYO AISLADO. Consultar etapas, preparar expediente, validar perfil posterior, revisar con evidencia y REVISADO, o abandonar con evidencia y ABANDONAR tras reconciliar. Las etapas de descubrimiento, instalación y restauración conservan la consola; no se lanzan automáticamente desde la GUI. Cambiar carpeta o fallar una acción invalida los controles. El ensayo sigue limitado a VM aislada y no aprueba producción. CI 37 aprobó unitarias y carga pero falló en validación de carpeta inexistente; se conserva la prueba y se corrige el tratamiento de resultados del worker, con diagnóstico adicional solo en prueba sintética. Se añade prueba gráfica de consulta y abandono con diario ficticio.

### 0.9.3 — ejecución guiada de ensayo
La etapa discover genera argumentos oficiales desde la interfaz con GENERAR ARGUMENTOS. La etapa install requiere copia XML revisada, SHA-256 coincidente, licencia LIC y la confirmación INSTALAR LABORATORIO. Los adaptadores validan firma, host y evidencias; no se autoriza instalación productiva. Para restore, COMPROBAR SQL ejecuta el adaptador con WhatIf: inspecciona SQL, respaldo, mapeos y espacio, guarda informe y no consume la etapa. No crea checkpoint ni reemplaza Surveillance; la restauración efectiva sigue en consola y requiere comprobar independientemente la vinculación de SQL a la instalación desechable. Desde 0.9.3 los nuevos informes de descubrimiento e instalación enlazan A/B; informes antiguos sin esos campos no son aptos para avanzar. No editar diarios: usar un nuevo ensayo limpio. CI solo verifica controles y bloqueos sintéticos, nunca ejecuta instaladores de Milestone ni SQL real.

### 0.9.4 — respaldo gráfico
En el host físico SQL original, seleccione carpeta protegida, perfil A, endpoint SQL local y CNF exportado manualmente. Consulte bases (no se seleccionan automáticamente), revise cobertura/espacio y hashes de perfil/CNF, seleccione bases elegibles y confirme CREAR RESPALDO SQL. El motor vuelve a verificar identidad de instancia, elegibilidad y hashes copiados. El progreso indica bases iniciadas, no porcentaje de bytes SQL; VERIFYONLY y hash no prueban restauración ni incluyen vídeo. Si falla, conserve y revise carpetas incompletas y vuelva a consultar. El respaldo real todavía requiere ensayo; CI usa archivos sintéticos sin SQL. No se cambia el adaptador de restauración ni se permite producción.

### 0.9.5
Restauración de ensayo integrada en Laboratorio, exige comprobación previa SQL, informe y hash, atestación separada y hash, confirmación RESTAURAR LABORATORIO. No habilita producción; mantiene guardas y respaldo preventivo. No certifica vinculación real SQL. Pruebas reales pendientes.

### 0.9.7 — Validación funcional
Tras revisar las cinco etapas, seleccione su carpeta en Laboratorio y abra Validación funcional. Seleccione una carpeta local protegida de evidencias, cargue el expediente o un functional-results.json guardado, indique responsable y seleccione una fila. Adjunte evidencia dentro de la carpeta (se calcula SHA-256), seleccione resultado y pulse Registrar resultado seleccionado. Pendiente no exige evidencia. Confirme REGISTRAR EVIDENCIAS y guarde para generar un borrador y un informe en una nueva carpeta de trabajo. Guarde antes de cambiar expediente, carpeta o borrador, porque se invalidan las selecciones en memoria. Reabrir valida todos los hashes existentes; no reemplaza evidencia modificada. No autoriza producción, upgrade ni retiro. Prueba real pendiente.

### 0.9.9 — Traslado por lotes
Pestaña de observación del ensayo A/B con creación, consulta, intención, exportación de plantilla y registro de resultado. No ejecuta el traslado. La revisión JSON se completa manualmente. Consulte ROLE-SWAP.md para confirmaciones y conservación del histórico.

### 0.9.10 — Editor de revisión por lote
Carga comprobaciones de la intención abierta, permite registrar resultados y hashes de adjuntos y guardar/reabrir borrador. Guardar no cierra el lote; registrar resultado sigue separado. No editar JSON a mano es necesario para el flujo gráfico.

### 0.9.13 — recuperación del traslado
Botón Reconciliar tras interrupción, perfil Destination nuevo, tabla de GUID y ubicación por hardware del lote y resumen. Guarda evidencia diagnóstica; no avanza el diario. Guarde borradores antes de reconciliar.

### 0.9.15 — histórico previo y posterior
En Traslado por lotes, use botones de carga y registro histórico según estado del diario. Se comparte el editor de comprobaciones; guarde antes de cambiar de fase, limpie el JSON para nueva plantilla y mantenga evidencias originales. La tabla posterior contrasta resultados por cámara sin afirmar reproducción verificada.

### 0.9.17 — panel central
Inicio incluye navegación, consulta de diarios y auditoría integral. Copie rutas de pestañas o seleccione resultados finales guardados; verifique mismo ensayo y hash original. Consultar progreso no correlaciona sitios; Generar auditoría integral usa motor 11A. Revise bloqueos y abra carpeta de informe. Resultados puntuales, no se actualizan automáticamente ni autorizan producción o retiro.

### 0.9.20 — piloto API experimental
Solo VM aislada autorizada. Seleccione coordinador revisado en Laboratorio, diario con histórico previo y primer lote abierto; pulse Consultar diario. En piloto API indique Gateway local y carpeta de evidencias común, cargue ocho comprobaciones en editor inferior. Guarde borrador con GUARDAR REVISION DE LOTE; se guarda en campo piloto separado y muestra hash para conservar por canal independiente. Introduzca ese hash, token temporal y confirmación EJECUTAR UN PILOTO API AISLADO. No combinar traslado manual y API. Tras intento, consulte estado y tarea con token nuevo y CONSULTAR PILOTO API. Si error, consulte diario, no repita. Success no verifica vídeo: complete revisión funcional normal. No se autoriza producción ni retiro. Token no persistido; progreso puntual, no polling automático.

### 0.9.22 — Corte A/B
En la pestaña Corte A/B seleccione paquete, SHA-256 original del manifiesto, perfil A exacto del paquete, perfil B y nombres exactos de servicios/GUID de B. Confirme PLANIFICAR CORTE AISLADO y conserve hash del plan. Consulte diario después de cambiar campos; con perfiles recientes registre intención. Observe ambos hosts después de operaciones oficiales externas; introduzca GUID de A únicamente tras registro del nuevo grabador. Cargue comprobaciones con JSON vacío, adjunte evidencias, registre cada resultado y guarde borrador con GUARDAR REVISION DE CORTE. Seleccione perfiles finales, consulte diario y registre con REGISTRAR RESULTADO DE CORTE. Cambios de campos invalidan la vista y borrador no guardado. Si hay interrupción, observe sin repetir ni revertir automáticamente. No es autorización de corte, traslado ni producción.

### 0.9.23 — actualización por componentes
Preparación permite evaluar versión y build y, con perfil avanzado Destination, mostrar lista de componentes y grabadores individuales con bloqueos. Cambiar entradas borra resultados. Sin ruta documentada no se habilita ejecución. Para migrar sin actualizar indique mismo release y confirme build.

### 0.9.24 — revisión posterior de actualización
En Preparación copie por separado el hash de revisión previa, conserve su perfil adyacente. Use Validación posterior para comparar perfiles, exportar plantilla y evaluar copia completada externamente con evidencias. Cambios de campos invalidan vista. No ejecuta recuperación automática.

## 0.9.26 — Guía asistida A/B
Seleccione carpeta de trabajo protegida, abra Inicio > Guía asistida, introduzca hosts distintos y responsable. En Confirmación exacta escriba CREAR GUIA ASISTIDA y pulse Crear guía. Conserve SHA-256 original fuera del diario. Antes de cada operación externa autorizada registre intención con REGISTRAR INTENCION; no ejecuta la acción. Abra módulo relacionado, siga procedimiento oficial, verifique y adjunte informe sin secretos. Seleccione aprobado/fallido y confirme REGISTRAR RESULTADO. Si se interrumpe, consulte diario con hash original, concilie estado real y registre resultado observado; nunca repita por defecto. Fallo bloquea el diario. La integridad de evidencia no prueba autenticidad, contenido ni aprobación. Copia local: seleccione paquete original y hash independiente del manifiesto; workspace distinto, confirmación COPIAR PAQUETE VERIFICADO. Transferencia remota sigue manual por medio autorizado; verificar de nuevo en B. No use adaptadores de laboratorio en servidores productivos. No desinstale B mientras histórico requerido. Si ZIP confiable queda bloqueado por RemoteSigned, desbloquee ZIP antes de extraer, sin cambiar políticas.

Recepción en B: tras transferencia manual autorizada seleccione paquete local y SHA-256 original, escriba VERIFICAR PAQUETE RECIBIDO y pulse Verificar recibido sin copiar. Genera informe separado; no duplica bases de datos. No valida contenido SQL ni autoriza restaurar.

## 0.9.27 — orden de trabajo guiado
Paso 0: crear carpeta protegida. Pestañas 1 Guía asistida, 2 Inventario, 3 Plan, 4 Respaldos, 5 Preparación. La pestaña 6 Simulación es opcional; 7–11 son exclusivamente LAB. La guía manual no exige un diario de laboratorio ni abre módulos experimentales. Cada campo muestra qué introducir, dónde conseguirlo, ejemplo y cuándo omitirlo. Las consultas SQL usan autenticación Windows integrada/TLS y permisos adecuados de la cuenta de ejecución, no credenciales sa; el token API es temporal e independiente. No usar valores ilustrativos como datos reales. Confirmaciones separadas para creación de guía, registro de etapa y copia/recepción. No modifica IDs ni orden de etapas persistidas. No cambia políticas de seguridad.

En Guía asistida hay una sección desplegable de credenciales: diferencia sesión Windows, login SQL, cuenta de servicio SQL, usuario VMS, contraseña de configuración, token y licencia. No guarda secretos. La confirmación del resultado tiene un campo independiente; el selector de operación propone Intercambiar funciones sin actualización, siempre revisable por el técnico. Examinar permite crear la carpeta de trabajo; se deben comprobar permisos antes de usarla.
