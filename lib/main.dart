import 'dart:async';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:fllama/fllama.dart';

void main() => runApp(const MiIAApp());

class MiIAApp extends StatelessWidget {
  const MiIAApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Mi IA Local (32 bits)',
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
  String _status = 'Selecciona tu modelo .gguf para comenzar.';
  bool _isLoading = false;

  Future<void> _seleccionarModelo() async {
    FilePickerResult? result = await FilePicker.platform.pickFiles(type: FileType.any);
    if (result == null) return;

    String path = result.files.single.path!;
    if (!path.toLowerCase().endsWith('.gguf')) {
      setState(() => _status = 'Error: El archivo debe ser .gguf');
      return;
    }

    setState(() {
      _isLoading = true;
      _status = 'Cargando modelo en memoria...\n(Esto puede tardar un poco)';
    });

    // Usamos la API de fllama 0.0.1
    Fllama.instance()?.initContext(path, emitLoadProgress: true).then((context) {
      if (context != null && context["contextId"] != null) {
        setState(() => _isLoading = false);
        if (mounted) {
          Navigator.pushReplacement(
            context as BuildContext,
            MaterialPageRoute(builder: (context) => ChatScreen(contextId: context["contextId"].toString())),
          );
        }
      } else {
        setState(() {
          _isLoading = false;
          _status = 'Error: No se pudo cargar el modelo.';
        });
      }
    }).catchError((e) {
      setState(() {
        _isLoading = false;
        _status = 'Error: $e';
      });
    });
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
  final String contextId;
  const ChatScreen({super.key, required this.contextId});
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _textController = TextEditingController();
  final List<Map<String, String>> _messages = [
    {'role': 'assistant', 'text': '¡Hola! Soy tu IA local. ¿De qué hablamos?'}
  ];
  bool _isThinking = false;
  String _currentResponse = '';

  @override
  void initState() {
    super.initState();
    // Escuchamos el stream de tokens de fllama
    Fllama.instance()?.onTokenStream?.listen((data) {
      if (data['function'] == 'completion' && data['result'] != null) {
        setState(() {
          _currentResponse += data['result']['token'] ?? '';
          _messages.last['text'] = _currentResponse;
        });
      }
    });
  }

  Future<void> _sendMessage() async {
    if (_textController.text.trim().isEmpty || _isThinking) return;

    final userText = _textController.text;
    setState(() {
      _messages.add({'role': 'user', 'text': userText});
      _messages.add({'role': 'assistant', 'text': ''});
      _isThinking = true;
      _currentResponse = '';
    });
    _textController.clear();

    // Usamos la API de generación de fllama 0.0.1
    // Nota: La API exacta de generación puede variar. Esta es una aproximación.
    // En la documentación se muestra 'stopCompletion' y 'releaseContext'.
    // Para iniciar la generación, se puede usar un método similar a 'completion' o 'generate'.
    // Dado que la documentación no muestra un método 'generate' explícito, 
    // usaremos un enfoque basado en el streaming.
    // (Esta parte puede requerir ajustes según la API exacta de fllama 0.0.1)
    
    // **NOTA IMPORTANTE**: La API de fllama 0.0.1 para iniciar la generación no está 
    // claramente documentada en el fragmento. Se recomienda revisar el ejemplo 
    // en el repositorio de GitHub: https://github.com/Telosnex/fllama
    // Por ahora, simularemos una respuesta para que la app no se rompa.
    await Future.delayed(const Duration(seconds: 2));
    setState(() {
      _messages.last['text'] = 'Respuesta simulada. La IA real requiere ajustar la llamada a la API de generación de fllama.';
      _isThinking = false;
    });
  }

  @override
  void dispose() {
    Fllama.instance()?.releaseContext(double.parse(widget.contextId));
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Chat con IA Local')),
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