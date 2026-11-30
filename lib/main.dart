Future<void> _seleccionarModelo() async {
  FilePickerResult? result = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: ['gguf'], // <-- Solo permite .gguf
  );

  if (result != null) {
    String path = result.files.single.path!;
    
    // Validación extra en Dart por si el teléfono ignora el filtro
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

    try {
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
        _status = 'Error al llamar a Rust: $e';
      });
    }
  }
}