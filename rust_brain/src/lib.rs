use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::sync::Mutex;
use std::path::Path;
use std::fs::File;
use candle_core::{Device, Tensor};
use candle_core::quantized::gguf_file;
use candle_transformers::models::quantized_qwen2::ModelWeights;
use tokenizers::Tokenizer;
use candle_transformers::generation::LogitsProcessor;

// Variables globales para mantener el modelo en RAM
static MODELO_RUTA: Mutex<Option<String>> = Mutex::new(None);
static MODELO: Mutex<Option<ModelWeights>> = Mutex::new(None);
static TOKENIZER: Mutex<Option<Tokenizer>> = Mutex::new(None);

#[no_mangle]
pub extern "C" fn cargar_modelo(path: *const c_char) -> *mut c_char {
    let c_str = unsafe { CStr::from_ptr(path) };
    let path_str = match c_str.to_str() {
        Ok(s) => s.to_string(),
        Err(_) => return CString::new("Error: Ruta invalida").unwrap().into_raw(),
    };

    let file_path = Path::new(&path_str);
    
    if !file_path.exists() || file_path.extension().unwrap_or_default().to_str().unwrap_or("") != "gguf" {
        return CString::new("Error: Archivo .gguf no encontrado o invalido").unwrap().into_raw();
    }

    let mut file = match File::open(&path_str) {
        Ok(f) => std::io::BufReader::new(f),
        Err(e) => return CString::new(format!("Error al abrir archivo: {}", e)).unwrap().into_raw(),
    };

    let device = Device::Cpu;

    // 1. Leer la estructura del archivo GGUF
    let content = match gguf_file::Content::read(&mut file) {
        Ok(c) => c,
        Err(e) => return CString::new(format!("Error GGUF: {}", e)).unwrap().into_raw(),
    };

    // 2. Cargar el Tokenizador (necesitamos el tokenizer.json)
    // Nota: Intentamos buscarlo en la misma carpeta que el .gguf
    let tokenizer_path = file_path.parent().unwrap().join("tokenizer.json");
    let tokenizer = if tokenizer_path.exists() {
        match Tokenizer::from_file(&tokenizer_path) {
            Ok(t) => t,
            Err(e) => return CString::new(format!("Error Tokenizer: {}", e)).unwrap().into_raw(),
        }
    } else {
        return CString::new("Error: Falta el archivo tokenizer.json en la misma carpeta que el modelo").unwrap().into_raw();
    };

    // 3. Cargar los pesos en RAM
    let model = match ModelWeights::from_gguf(content, &mut file, &device) {
        Ok(m) => m,
        Err(e) => return CString::new(format!("Error al cargar pesos: {}", e)).unwrap().into_raw(),
    };

    // Guardar en las variables globales
    *MODELO.lock().unwrap() = Some(model);
    *TOKENIZER.lock().unwrap() = Some(tokenizer);
    *MODELO_RUTA.lock().unwrap() = Some(path_str.clone());

    CString::new("¡Cerebro listo para chatear!").unwrap().into_raw()
}

#[no_mangle]
pub extern "C" fn generar_texto(input: *const c_char) -> *mut c_char {
    let c_str = unsafe { CStr::from_ptr(input) };
    let prompt = c_str.to_str().unwrap_or("");

    let mut model_lock = MODELO.lock().unwrap();
    let mut tokenizer_lock = TOKENIZER.lock().unwrap();

    let model = match model_lock.as_mut() {
        Some(m) => m,
        None => return CString::new("Error: Modelo no cargado").unwrap().into_raw(),
    };

    let tokenizer = match tokenizer_lock.as_ref() {
        Some(t) => t,
        None => return CString::new("Error: Tokenizer no cargado").unwrap().into_raw(),
    };

    let device = Device::Cpu;
    let mut tokens = match tokenizer.encode(prompt, true) {
        Ok(t) => t.get_ids().to_vec(),
        Err(_) => return CString::new("Error al tokenizar prompt").unwrap().into_raw(),
    };

    // Configuración de muestreo (temperatura)
    let mut logits_processor = LogitsProcessor::new(42, Some(0.7), None);
    let mut respuesta = String::new();

    // Bucle de generación (máximo 50 palabras para no colapsar los 2GB de RAM)
    for index in 0..50 {
        let input_tensor = match Tensor::new(tokens.as_slice(), &device) {
            Ok(t) => t.unsqueeze(0),
            Err(_) => return CString::new("Error creando tensor").unwrap().into_raw(),
        };

        let logits = match input_tensor.and_then(|t| model.forward(&t, index)) {
            Ok(l) => l,
            Err(e) => return CString::new(format!("Error en inferencia: {}", e)).unwrap().into_raw(),
        };

        let logits = match logits.squeeze(0) {
            Ok(l) => l,
            Err(_) => return CString::new("Error squeeze").unwrap().into_raw(),
        };

        let next_token = match logits_processor.sample(&logits) {
            Ok(t) => t,
            Err(_) => return CString::new("Error sampling").unwrap().into_raw(),
        };

        tokens.push(next_token);

        // Decodificar el token a texto
        if let Ok(texto) = tokenizer.decode(&[next_token], true) {
            respuesta.push_str(&texto);
        }

        // Detenerse si encuentra el token de fin de texto
        if next_token == tokenizer.token_to_id("<|im_end|>").unwrap_or(151645) {
            break;
        }
    }

    CString::new(respuesta).unwrap().into_raw()
}

#[no_mangle]
pub extern "C" fn liberar_memoria(ptr: *mut c_char) {
    if ptr.is_null() { return; }
    unsafe { let _ = CString::from_raw(ptr); }
}