use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::sync::Mutex;
use std::path::Path;
use std::fs::File;
use std::panic;
use candle_core::{Device, Tensor};
use candle_core::quantized::gguf_file;
use candle_transformers::models::quantized_llama::ModelWeights;
use tokenizers::Tokenizer;
use candle_transformers::generation::LogitsProcessor;

static MODELO_RUTA: Mutex<Option<String>> = Mutex::new(None);
static MODELO: Mutex<Option<ModelWeights>> = Mutex::new(None);
static TOKENIZER: Mutex<Option<Tokenizer>> = Mutex::new(None);

#[no_mangle]
pub extern "C" fn cargar_modelo(model_path: *const c_char, tokenizer_path: *const c_char) -> *mut c_char {
    let model_cstr = unsafe { CStr::from_ptr(model_path) };
    let model_str = match model_cstr.to_str() {
        Ok(s) => s.to_string(),
        Err(_) => return CString::new("Error: Ruta invalida del modelo").unwrap().into_raw(),
    };

    let tokenizer_cstr = unsafe { CStr::from_ptr(tokenizer_path) };
    let tokenizer_str = match tokenizer_cstr.to_str() {
        Ok(s) => s.to_string(),
        Err(_) => return CString::new("Error: Ruta invalida del tokenizer").unwrap().into_raw(),
    };

    let file_path = Path::new(&model_str);
    if !file_path.exists() {
        return CString::new("Error: Archivo .gguf no encontrado").unwrap().into_raw();
    }
    
    let tokenizer_file_path = Path::new(&tokenizer_str);
    if !tokenizer_file_path.exists() {
        return CString::new("Error: Archivo tokenizer.json no encontrado").unwrap().into_raw();
    }

    let mut file = match File::open(&model_str) {
        Ok(f) => std::io::BufReader::new(f),
        Err(e) => return CString::new(format!("Error al abrir modelo: {}", e)).unwrap().into_raw(),
    };

    let device = Device::Cpu;

    let content = match gguf_file::Content::read(&mut file) {
        Ok(c) => c,
        Err(e) => return CString::new(format!("Error GGUF: {}", e)).unwrap().into_raw(),
    };

    let tokenizer = match Tokenizer::from_file(tokenizer_file_path) {
        Ok(t) => t,
        Err(e) => return CString::new(format!("Error Tokenizer: {}", e)).unwrap().into_raw(),
    };

    let model = match ModelWeights::from_gguf(content, &mut file, &device) {
        Ok(m) => m,
        Err(e) => return CString::new(format!("Error al cargar pesos: {}", e)).unwrap().into_raw(),
    };

    *MODELO.lock().unwrap() = Some(model);
    *TOKENIZER.lock().unwrap() = Some(tokenizer);
    *MODELO_RUTA.lock().unwrap() = Some(model_str.clone());

    CString::new("¡Cerebro listo para chatear!").unwrap().into_raw()
}

#[no_mangle]
pub extern "C" fn generar_texto(input: *const c_char) -> *mut c_char {
    // El escudo: Atrapa cualquier error interno de la IA y evita que la app se cierre
    let result = panic::catch_unwind(|| {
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

        let mut logits_processor = LogitsProcessor::new(42, Some(0.7), None);
        let mut respuesta = String::new();

        let input_tensor = match Tensor::new(tokens.as_slice(), &device) {
            Ok(t) => match t.unsqueeze(0) {
                Ok(t) => t,
                Err(_) => return CString::new("Error unsqueeze").unwrap().into_raw(),
            },
            Err(_) => return CString::new("Error creando tensor").unwrap().into_raw(),
        };

        let logits = match model.forward(&input_tensor, 0) {
            Ok(l) => l,
            Err(e) => return CString::new(format!("Error en inferencia: {}", e)).unwrap().into_raw(),
        };

        let logits = match logits.squeeze(0) {
            Ok(l) => l,
            Err(_) => return CString::new("Error squeeze").unwrap().into_raw(),
        };
        
        let seq_len = match logits.dim(0) {
            Ok(l) => l,
            Err(_) => return CString::new("Error dim").unwrap().into_raw(),
        };

        let logits = match logits.get(seq_len - 1) {
            Ok(l) => l,
            Err(_) => return CString::new("Error get").unwrap().into_raw(),
        };

        let mut next_token = match logits_processor.sample(&logits) {
            Ok(t) => t,
            Err(_) => return CString::new("Error sampling").unwrap().into_raw(),
        };

        tokens.push(next_token);

        if let Ok(texto) = tokenizer.decode(&[next_token], true) {
            respuesta.push_str(&texto);
        }

        // Reducido a 10 tokens para minimizar el uso de RAM al extremo
        for _ in 0..10 {
            if next_token == tokenizer.token_to_id("<|im_end|>").unwrap_or(2) {
                break;
            }

            let input_tensor = match Tensor::new(&[next_token], &device) {
                Ok(t) => match t.unsqueeze(0) {
                    Ok(t) => t,
                    Err(_) => return CString::new("Error unsqueeze").unwrap().into_raw(),
                },
                Err(_) => return CString::new("Error creando tensor").unwrap().into_raw(),
            };

            let offset = tokens.len() - 1;
            
            let logits = match model.forward(&input_tensor, offset) {
                Ok(l) => l,
                Err(e) => return CString::new(format!("Error en inferencia: {}", e)).unwrap().into_raw(),
            };

            let logits = match logits.squeeze(0) {
                Ok(l) => l,
                Err(_) => return CString::new("Error squeeze").unwrap().into_raw(),
            };

            let logits = match logits.squeeze(0) {
                Ok(l) => l,
                Err(_) => return CString::new("Error squeeze 2").unwrap().into_raw(),
            };

            next_token = match logits_processor.sample(&logits) {
                Ok(t) => t,
                Err(_) => return CString::new("Error sampling").unwrap().into_raw(),
            };

            tokens.push(next_token);

            if let Ok(texto) = tokenizer.decode(&[next_token], true) {
                respuesta.push_str(&texto);
            }
        }

        CString::new(respuesta).unwrap().into_raw()
    });

    match result {
        Ok(ptr) => ptr,
        Err(_) => CString::new("Error: La IA experimentó un fallo de memoria (OOM). Intenta con un texto más corto.").unwrap().into_raw(),
    }
}

#[no_mangle]
pub extern "C" fn liberar_memoria(ptr: *mut c_char) {
    if ptr.is_null() { return; }
    unsafe { let _ = CString::from_raw(ptr); }
}