import 'dart:ffi';
import 'dart:io';
import 'package:ffi/ffi.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

typedef ProcesarTextoNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef ProcesarTextoDart = Pointer<Utf8> Function(Pointer<Utf8>);
typedef LiberarMemoriaNative = Void Function(Pointer<Utf8>);
typedef LiberarMemoriaDart = void Function(Pointer<Utf8>);
typedef CargarModeloNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef CargarModeloDart = Pointer<Utf8> Function(Pointer<Utf8>);

void main() => runApp(const MiIAApp());

class MiIAApp extends StatelessWidget {
  const MiIAApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Mi IA en Rust',
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple), useMaterial3: true),
      home: const ChatScreen(),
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
  final List<Map<String, String>> _messages = [];
  
  DynamicLibrary? _lib;
  ProcesarTextoDart? _procesarTexto;
  LiberarMemoriaDart? _liberarMemoria;
  CargarModeloDart? _cargarModelo;

  bool _isDownloading = true;
  bool _isLoadingModel = false;
  double _downloadProgress = 0;

  @override
  void initState() {
    super.initState();
    _prepararCerebro();
  }

  Future<void> _prepararCerebro() async {
    try {
      _lib = DynamicLibrary.open('librust_brain.so');
      _procesarTexto = _lib!.lookupFunction<ProcesarTextoNative, ProcesarTextoDart>('procesar_texto');
      _liberarMemoria = _lib!.lookupFunction<LiberarMemoriaNative, LiberarMemoriaDart>('liberar_memoria');
      _cargarModelo = _lib!.lookupFunction<CargarModeloNative, CargarModeloDart>('cargar_modelo');

      final dir = await getApplicationDocumentsDirectory();
      final modelPath = '${dir.path}/qwen.gguf';
      final file = File(modelPath);

      if (!await file.exists()) {
        // DESCARGAR MODELO
        final url = Uri.parse('https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/main/qwen2.5-0.5b-instruct-q4_k_m.gguf');
        final response = await http.Client().send(http.Request('GET', url));
        final contentLength = response.contentLength ?? 0;
        
        final sink = file.openWrite();
        int downloaded = 0;

        await for (final chunk in response.stream) {
          sink.add(chunk);
          downloaded += chunk.length;
          setState(() {
            _downloadProgress = downloaded / contentLength;
          });
        }
        await sink.close();
      }

      // CARGAR MODELO EN RUST
      setState(() {
        _isDownloading = false;
        _isLoadingModel = true;
      });

      final pathPtr = modelPath.toNativeUtf8();
      final resultPtr = _cargarModelo!(pathPtr);
      malloc.free(pathPtr);

      setState(() {
        _isLoadingModel = false;
        _messages.add({'role': 'assistant', 'text': '¡Hola! Mi cerebro Qwen está listo en Rust. ¿De qué hablamos?'});
      });

    } catch (e) {
      setState(() {
        _isDownloading = false;
        _messages.add({'role': 'assistant', 'text': 'Error crítico: $e'});
      });
    }
  }

  void _sendMessage() {
    if (_textController.text.trim().isEmpty || _procesarTexto == null) return;

    final userText = _textController.text;
    setState(() {
      _messages.add({'role': 'user', 'text': userText});
      _messages.add({'role': 'assistant', 'text': 'Pensando...'});
    });
    _textController.clear();

    // Nota: Esto bloqueará la UI un momento porque la IA piensa. 
    // Para una versión 1.0 está bien, luego lo haremos en segundo plano.
    try {
      final inputPtr = userText.toNativeUtf8();
      final resultPtr = _procesarTexto!(inputPtr);
      final respuestaRust = resultPtr.toDartString();
      
      malloc.free(inputPtr);
      _liberarMemoria!(resultPtr);

      setState(() {
        _messages.removeLast();
        _messages.add({'role': 'assistant', 'text': respuestaRust});
      });
    } catch (e) {
      setState(() {
        _messages.removeLast();
        _messages.add({'role': 'assistant', 'text': 'Error: $e'});
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isDownloading || _isLoadingModel) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(20.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (_isDownloading) ...[
                  Text('Descargando Cerebro (350MB)...', style: const TextStyle(fontSize: 18)),
                  const SizedBox(height: 20),
                  LinearProgressIndicator(value: _downloadProgress),
                  const SizedBox(height: 10),
                  Text('${(_downloadProgress * 100).toStringAsFixed(1)}%'),
                ] else ...[
                  const CircularProgressIndicator(),
                  const SizedBox(height: 20),
                  const Text('Cargando Inteligencia Artificial en Rust...', style: TextStyle(fontSize: 18)),
                ]
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Mi IA (Rust Local)')),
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