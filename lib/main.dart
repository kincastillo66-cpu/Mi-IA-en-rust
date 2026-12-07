import 'dart:ffi';
import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart'; // <-- Importante para usar compute
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';

typedef CargarModeloNative = Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>);
typedef CargarModeloDart = Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>);
typedef GenerarTextoNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef GenerarTextoDart = Pointer<Utf8> Function(Pointer<Utf8>);
typedef LiberarMemoriaNative = Void Function(Pointer<Utf8>);
typedef LiberarMemoriaDart = void Function(Pointer<Utf8>);

void main() => runApp(const MiIAApp());

// FUNCIÓN A NIVEL SUPERIOR: compute la ejecutará en un hilo aislado de forma segura
String ejecutarInferenciaEnRust(String prompt) {
  final lib = DynamicLibrary.open('librust_brain.so');
  final generarTexto = lib.lookupFunction<GenerarTextoNative, GenerarTextoDart>('generar_texto');
  final liberarMemoria = lib.lookupFunction<LiberarMemoriaNative, LiberarMemoriaDart>('liberar_memoria');

  final promptPtr = prompt.toNativeUtf8();
  final resultPtr = generarTexto(promptPtr);
  final respuestaRust = resultPtr.toDartString();

  malloc.free(promptPtr);
  liberarMemoria(resultPtr);

  return respuestaRust;
}

class MiIAApp extends StatelessWidget {
  const MiIAApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Mi IA en Rust',
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple), useMaterial3: true),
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
      setState(() => _status = 'Selecciona tu archivo .gguf');
      FilePickerResult? resultGguf = await FilePicker.platform.pickFiles(type: FileType.any);
      if (resultGguf == null) return;
      String pathGguf = resultGguf.files.single.path!;
      
      if (!pathGguf.toLowerCase().endsWith('.gguf')) {
        setState(() => _status = 'Error: El archivo del modelo debe ser .gguf');
        return;
      }

      setState(() => _status = 'Ahora selecciona el archivo tokenizer.json');
      FilePickerResult? resultTokenizer = await FilePicker.platform.pickFiles(type: FileType.any);
      if (resultTokenizer == null) return;
      String pathTokenizer = resultTokenizer.files.single.path!;
      
      if (!pathTokenizer.toLowerCase().endsWith('.json')) {
        setState(() => _status = 'Error: El tokenizador debe ser un archivo .json');
        return;
      }

      setState(() {
        _isLoading = true;
        _status = 'Cargando modelo en memoria...\n(Esto puede tardar un poco)';
      });

      final lib = DynamicLibrary.open('librust_brain.so');
      final cargarModelo = lib.lookupFunction<CargarModeloNative, CargarModeloDart>('cargar_modelo');
      final liberarMemoria = lib.lookupFunction<LiberarMemoriaNative, LiberarMemoriaDart>('liberar_memoria');

      final ggufPtr = pathGguf.toNativeUtf8();
      final tokenizerPtr = pathTokenizer.toNativeUtf8();

      final resultPtr = cargarModelo(ggufPtr, tokenizerPtr);
      final respuesta = resultPtr.toDartString();

      malloc.free(ggufPtr);
      malloc.free(tokenizerPtr);
      liberarMemoria(resultPtr);

      setState(() => _isLoading = false);

      if (respuesta.contains("listo")) {
        Navigator.pushReplacement(context, MaterialPageRoute(builder: (context) => const ChatScreen()));
      } else {
        setState(() => _status = 'Error: $respuesta');
      }
    } catch (e) {
      setState(() {
        _isLoading = false;
        _status = 'Error: $e';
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
              Text(_status, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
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

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _textController = TextEditingController();
  final List<Map<String, String>> _messages = [
    {'role': 'assistant', 'text': '¡Hola! Soy SmolLM en Rust. ¿De qué hablamos?'}
  ];
  bool _isThinking = false;

  Future<void> _sendMessage() async {
    if (_textController.text.trim().isEmpty || _isThinking) return;

    final userText = _textController.text;
    setState(() {
      _messages.add({'role': 'user', 'text': userText});
      _messages.add({'role': 'assistant', 'text': 'Pensando...'});
      _isThinking = true;
    });
    _textController.clear();

    try {
      final prompt = "<|im_start|>user\n$userText<|im_end|>\n<|im_start|>assistant\n";
      
      // Usamos compute en lugar de Isolate.run. 
      // compute SOLO acepta funciones de nivel superior y datos simples como el String 'prompt'.
      final respuestaRust = await compute(ejecutarInferenciaEnRust, prompt);

      setState(() {
        _messages.removeLast();
        _messages.add({'role': 'assistant', 'text': respuestaRust});
        _isThinking = false;
      });
    } catch (e) {
      setState(() {
        _messages.removeLast();
        _messages.add({'role': 'assistant', 'text': 'Error: $e'});
        _isThinking = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Chat con SmolLM (Rust)')),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: _messages.length,
              itemBuilder: (context, index) {
                final msg = _messages[index];
                final isUser = msg['role'] == 'user';
                return Align(
                  alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isUser ? Colors.deepPurple.shade100 : Colors.grey.shade200,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(msg['text'] ?? '', style: const TextStyle(fontSize: 16)),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _textController,
                    decoration: const InputDecoration(hintText: 'Escribe un mensaje...', border: OutlineInputBorder()),
                    onSubmitted: (_) => _sendMessage(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(onPressed: _sendMessage, icon: const Icon(Icons.send)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}