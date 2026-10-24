# control_app

Aplicacion Flutter para Android con pantallas de inicio e inventario, y datos alojados en Supabase.

## Ejecutar en un telefono Android

1. Instala Flutter, Android Studio y los componentes del Android SDK requeridos por Flutter.
2. En el telefono, activa las opciones de desarrollador y la depuracion USB.
3. Conecta el telefono por USB, acepta el dialogo de autorizacion y comprueba que aparece:

   ```powershell
   flutter devices
   ```

4. Abre el proyecto en VS Code, selecciona el telefono en el selector de dispositivos de Flutter y pulsa `F5`. La configuracion **Control App (Android)** inicia `lib/main.dart` en modo depuracion.

Tambien puedes iniciarla desde la terminal:

```powershell
flutter run -d <device-id>
```

Para usar el emulador Android configurado en este entorno:

```powershell
flutter emulators --launch Medium_Phone_API_37.0
flutter run
```

La app necesita acceso a Internet para consultar Supabase. El permiso de red esta incluido en el manifiesto principal de Android.

## Comprobaciones

```powershell
flutter analyze
flutter test
flutter build apk --debug
```

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.
