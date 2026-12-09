# Normas de mantenimiento

- Nombres de codigo, funciones, tipos y archivos en ingles; interfaz y documentacion operativa en espanol.
- PowerShell: Verb-Noun, cuatro espacios, funciones pequenas, parametros tipados y errores explicitos. Mantener compatibilidad con Windows PowerShell 5.1 (archivos fuente ASCII o UTF-8 con BOM).
- Documentar responsabilidad del modulo, contratos, limites y decisiones peligrosas. Evitar comentarios obvios linea por linea.
- No mezclar UI con inventario, adaptadores de instalacion, SQL o motor de ejecucion.
- Toda operacion mutante futura necesita precondiciones, simulacion, aprobacion, registro, verificacion posterior y estrategia de recuperacion.
- No ejecutar argumentos de instalacion supuestos. Registrar fuente oficial, version, edicion, compilacion y pruebas de laboratorio por adaptador.
- Nunca registrar secretos ni incluir datos reales en tests. No usar Win32_Product, que puede iniciar reparaciones MSI.
- No editar directamente tablas internas de XProtect; usar mecanismos oficiales.
- No activar dos servidores con identidades duplicadas; proteger grabaciones e historicos antes de cualquier cambio de rol.
- Actualizar ROADMAP y pruebas junto al cambio; CI verde no equivale a certificacion en produccion.

- No modificar IDs, orden o significado de pasos existentes sin versionar el esquema y definir migracion de estado. Un flujo de simulacion nunca se convierte en produccion. Ante interrupcion de un adaptador real, reconciliar estado antes de reejecutar.

- No agregar rutas al catalogo basandose solo en orden cronologico. Requerir documentacion oficial por edicion/release, condiciones y revision de builds/parches. Mantener la aprobacion productiva separada de la evaluacion.

- Comparar dispositivos por GUID y sitio; no deducir propietario por nombre. No equiparar cambio de grabador con traslado de medios. No retirar servicios ni borrar almacenamiento sin pruebas independientes de historico y Evidence Lock.

- Mantener la UI separada de las operaciones; reutilizar los modulos y conservar bloqueos. No construir comandos arbitrarios con entradas de usuario. Agregar archivos nuevos necesarios a la lista explicita del empaquetado y pruebas de carga XAML.

- No deducir argumentos de instalacion por nombre; obtenerlos del binario oficial exacto y revisar el esquema. No almacenar valores XML sensibles en reportes. Verificar que informes de ensayo corresponden al manifiesto y a todas las bases.

- Nunca reutilizar XML de instalacion nueva para modificar parametros durante una actualizacion. No registrar valores XML ni secretos. Un codigo de salida exitoso o rol detectado no prueba funcionamiento; conservar intencion y reconciliar antes de reintentar.

- REPLACE solo se admite en el adaptador de laboratorio desechable con respaldo previo verificado e identidad local comprobada. No forzar sesiones, no iniciar servicios sin revision de recuperacion y no convertir coincidencia de GUID en aprobacion funcional.

- Para actualizar no usar argumentos de instalacion nueva. No lanzar salto sin arista oficial, respaldo y evidencia de laboratorio. Al modificar scripts, usar sustituciones literales y comprobar sintaxis; no interpolar referencias de reemplazo.

- Mantener el coordinador real de laboratorio separado de la simulacion. Registrar intencion antes de invocar adaptadores y verificar evidencia antes de permitir el siguiente paso. No reintentar una operacion incierta ni eliminar marcadores. No convertir revision humana en autorizacion productiva.

- El instalador de la herramienta no instala Milestone ni cambia servicios o politicas. Compilar solo desde payload allowlisted, con manifiesto, y conservar workspaces fuera del directorio instalado. CI verde no certifica produccion. Mantener checklist y pruebas de distribucion.
