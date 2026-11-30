import 'dart:ffi';
import 'dart:io';
import 'package:ffi/ffi.dart';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';

typedef CargarModeloNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef CargarModeloDart = Pointer<Utf8> Function(Pointer<Utf8>);
typedef LiberarMemoriaNative = Void Function(Pointer<Utf8>);
typedef LiberarMemoriaDart = void Function(Pointer<Utf8>);

void main() => runApp(const MiIAApp());

class MiIAApp extends StatelessWidget {
  const MiIAApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Mi IA en Rust',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
        useMaterial3: true,
      ),
      home: const ConfigScreen(),
    );
  }
}

class ConfigScreen extends StatefulWidget {
  const ConfigScreen({super.key});
  @override
  State<ConfigScreen> createState() => _ConfigScreenState();
}

class _ConfigScreenState extends State<ConfigScreen> {
  String _status = 'No hay modelo cargado.';
  bool _isLoading = false;

  Future<void> _seleccionarModelo() async {
    try {
      setState(() {
        _status = 'Abriendo explorador de archivos...';
      });
      
      // Usamos FileType.any para evitar el error de filtros personalizados en Android
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.any,
      );

      if (result == null) {
        setState(() {
          _status = 'Selección cancelada.';
        });
        return;
      }

      String path = result.files.single.path!;

      // Validación manual: si no es .gguf, lo rechazamos
      if (!path.toLowerCase().endsWith('.gguf')) {
        setState(() {
          _status = 'Error: El archivo debe tener la extensión .gguf';
        });
        return;
      }

      setState(() {
        _isLoading = true;
        _status = 'Cargando modelo desde: $path';
      });

      final lib = DynamicLibrary.open('librust_brain.so');
      final cargarModelo = lib.lookupFunction<CargarModeloNative, CargarModeloDart>('cargar_modelo');
      final liberarMemoria = lib.lookupFunction<LiberarMemoriaNative, LiberarMemoriaDart>('liberar_memoria');

      final pathPtr = path.toNativeUtf8();
      final resultPtr = cargarModelo(pathPtr);
      final respuesta = resultPtr.toDartString();

      malloc.free(pathPtr);
      liberarMemoria(resultPtr);

      setState(() {
        _isLoading = false;
        _status = 'Rust dice: $respuesta';
      });
    } catch (e) {
      setState(() {
        _isLoading = false;
        _status = 'Error del selector o de Rust: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Configuración')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.memory, size: 80, color: Colors.deepPurple),
              const SizedBox(height: 20),
              Text(
                _status,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16),
              ),
              const SizedBox(height: 30),
              if (_isLoading) const CircularProgressIndicator(),
              if (!_isLoading)
                ElevatedButton.icon(
                  onPressed: _seleccionarModelo,
                  icon: const Icon(Icons.folder_open),
                  label: const Text('Buscar Modelo .gguf'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}