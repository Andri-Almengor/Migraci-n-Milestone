# Distribución de Windows — preview 0.9.4

## Descargar
En GitHub, abrir el Pull Request #1 y la pestaña Checks o Actions. Seleccionar una ejecución exitosa correspondiente al commit deseado. En Artifacts, descargar DMS-XProtect-Migration-Manager-0.9.4-preview. El paquete de Actions contiene ZIP portable, EXE de instalación y archivos .sha256. Si no hay ejecución exitosa con artefacto, no hay distribución validada por CI. Los artefactos expiran a los 14 días. No confundir el ZIP de código fuente de GitHub con la distribución construida.

## Instalar la herramienta
Requisitos: Windows Server con Desktop Experience, PowerShell 5.1 x64, permisos de administrador para instalar en Program Files y aprobación del software por la organización. El EXE preliminar no está firmado; verificar su SHA-256 por canal confiable y respetar controles de ejecución. En Server Core usar CLI desde ZIP portable. No instalar en un servidor de clientes para ejecutar ensayos: usar VM separada y desechable.

1. Comprobar SHA-256 del archivo con Get-FileHash -Algorithm SHA256.
2. Ejecutar DMS-XProtect-Migration-Manager-preview-setup.exe y seguir asistente en español. Por defecto instala en Program Files\DMS\XProtect Migration Manager Preview.
3. Abrir acceso directo de escritorio opcional o menú Inicio. No solicita elevación automática de la aplicación ni cambia ExecutionPolicy.
4. Crear carpeta local protegida fuera de instalación; seleccionarla en la UI. Para respaldo SQL otorgar acceso necesario a cuenta de servicio. No almacenar licencias, backups ni información de clientes en carpeta de instalación ni GitHub.
5. Para desinstalar usar Aplicaciones instaladas. Cerrar herramienta y consolas primero. El instalador no contiene instrucciones de borrado recursivo de workspaces; mantenerlos siempre fuera de la instalación.

## Compilar desde código
Desde Windows PowerShell 5.1 x64, con Inno Setup 6 (versión con soporte x64compatible, 6.3 o posterior) instalado desde fuente confiable:

```powershell
.\tests\Run-Tests.ps1
powershell.exe -NoProfile -STA -File .\Start-Desktop.ps1 -SmokeTest
.\build\New-PortablePackage.ps1
.\build\New-InstallerPackage.ps1
```

El segundo script detecta ISCC.exe instalado o acepta -Compiler con su ruta exacta. No descarga compiladores. Los resultados se escriben en artifacts y no se sobrescriben. Los dos paquetes contienen únicamente código y documentación allowlisted. El manifiesto de payload permite comprobar integridad, no autenticidad. No ejecutar Test-Distribution.ps1 en un servidor real: instala y desinstala la herramienta en un runner/VM de prueba desechable.

## Límites
La distribución no instala XProtect, SQL ni servicios. Es una versión preliminar para laboratorio, no un producto listo para migrar A/B. La carga XAML/CLI y las pruebas de instalación son comprobaciones técnicas, no pruebas de interacción visual, SQL, API, video ni de migración. Seguir VALIDATION-CHECKLIST.md.

## Si la ventana se cierra al abrir
Desde 0.9.1 los accesos directos usan Start-Desktop.cmd y Start-Console.cmd. Conservan la salida en caso de error. En 0.9.0 el acceso directo invocaba PowerShell directamente y podía cerrarse antes de mostrar el error. En esa versión, abrir CMD y ejecutar `"C:\Program Files\DMS\XProtect Migration Manager Preview\Start-Desktop.cmd"`. Si PowerShell bloquea scripts, consultar `Get-ExecutionPolicy -List` y reportar el mensaje. No se modifica ExecutionPolicy, AppLocker ni WDAC; solicitar a TI aprobación de la herramienta o scripts firmados según corresponda. No se ha determinado aún la causa del fallo reportado en el equipo del operador.
