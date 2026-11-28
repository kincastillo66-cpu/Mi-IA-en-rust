use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::sync::Mutex;
use llama_cpp_2::{
    context::params::LlamaContextParams,
    llama_backend::LlamaBackend,
    llama_batch::LlamaBatch,
    model::{params::LlamaModelParams, AddBos, LlamaModel, Special},
    sampling::LlamaSampler,
};

static MODELO: Mutex<Option<LlamaModel>> = Mutex::new(None);
static BACKEND: std::sync::OnceLock<LlamaBackend> = std::sync::OnceLock::new();

#[no_mangle]
pub extern "C" fn cargar_modelo(path: *const c_char) -> *mut c_char {
    let c_str = unsafe { CStr::from_ptr(path) };
    let path_str = match c_str.to_str() {
        Ok(s) => s,
        Err(_) => return CString::new("Error: Ruta invalida").unwrap().into_raw(),
    };

    let backend = BACKEND.get_or_init(|| LlamaBackend::init().expect("Fallo al iniciar backend"));
    let model_params = LlamaModelParams::default();

    match LlamaModel::load_from_file(backend, path_str, &model_params) {
        Ok(model) => {
            let mut lock = MODELO.lock().unwrap();
            *lock = Some(model);
            CString::new("Modelo cargado en RAM").unwrap().into_raw()
        }
        Err(e) => CString::new(format!("Error al cargar: {}", e)).unwrap().into_raw(),
    }
}

#[no_mangle]
pub extern "C" fn procesar_texto(input: *const c_char) -> *mut c_char {
    let c_str = unsafe { CStr::from_ptr(input) };
    let prompt = c_str.to_str().unwrap_or("");

    let lock = MODELO.lock().unwrap();
    let model = match lock.as_ref() {
        Some(m) => m,
        None => return CString::new("Error: El modelo no esta cargado.").unwrap().into_raw(),
    };

    let backend = BACKEND.get().unwrap();
    let ctx_params = LlamaContextParams::default();
    let mut ctx = match model.new_context(backend, ctx_params) {
        Ok(c) => c,
        Err(_) => return CString::new("Error al crear contexto").unwrap().into_raw(),
    };

    // 1. Tokenizar usando str_to_token (NO usar tokenize)
    let tokens = match model.str_to_token(prompt, AddBos::Always) {
        Ok(t) => t,
        Err(_) => return CString::new("Error al tokenizar").unwrap().into_raw(),
    };

    // 2. Preparar y decodificar el batch inicial
    let prompt_length = tokens.len() as i32;
    let batch_size = std::cmp::max(prompt_length, 64) as usize;
    let mut batch = LlamaBatch::new(batch_size, 1);
    let last_index = prompt_length - 1;

    for (i, token) in (0_i32..).zip(tokens.into_iter()) {
        let is_last = i == last_index;
        batch.add(token, i, &[0], is_last).unwrap();
    }
    ctx.decode(&mut batch).unwrap();

    // 3. Bucle de generación
    let mut sampler = LlamaSampler::greedy();
    let mut respuesta = String::new();
    let mut decoder = encoding_rs::UTF_8.new_decoder();

    for _ in 0..150 {
        let token = sampler.sample(&ctx, batch.n_tokens() - 1);
        sampler.accept(token);

        // Comprobar fin de generación
        if model.is_eog_token(token) {
            break;
        }

        // Convertir token a bytes y luego a String
        let token_bytes = match model.token_to_bytes(token, Special::Tokenize) {
            Ok(bytes) => bytes,
            Err(_) => break,
        };

        let mut decode_buffer = String::with_capacity(32);
        let _ = decoder.decode_to_string(&token_bytes, &mut decode_buffer, false);
        respuesta.push_str(&decode_buffer);

        // Preparar el siguiente token en el batch
        let mut gen_batch = LlamaBatch::new(1, 1);
        let pos = batch.n_tokens() as i32;
        gen_batch.add(token, pos, &[0], true).unwrap();
        ctx.decode(&mut gen_batch).unwrap();
        batch.add(token, pos, &[0], true).unwrap();
    }

    CString::new(respuesta).unwrap().into_raw()
}

#[no_mangle]
pub extern "C" fn liberar_memoria(ptr: *mut c_char) {
    if ptr.is_null() { return; }
    unsafe { let _ = CString::from_raw(ptr); }
}