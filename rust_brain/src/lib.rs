use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::sync::Mutex;
use llama_cpp_2::{
    context::params::LlamaContextParams,
    llama_backend::LlamaBackend,
    llama_batch::LlamaBatch,
    model::{params::LlamaModelParams, AddBos, LlamaModel},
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

    // La firma correcta es load_from_file(&backend, path, &params)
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

    // La tokenización ahora usa str_to_token con AddBos::Always
    let tokens = match model.str_to_token(prompt, AddBos::Always) {
        Ok(t) => t,
        Err(_) => return CString::new("Error al tokenizar").unwrap().into_raw(),
    };

    // Crear un batch y añadir los tokens del prompt
    let mut batch = LlamaBatch::new(512, 1);
    let last_index = (tokens.len() - 1) as i32;
    for (i, token) in (0..).zip(tokens.into_iter()) {
        let is_last = i == last_index;
        // La firma de add es (token, pos, seq_id, logits)
        batch.add(token, i, &[0], is_last).unwrap();
    }
    ctx.decode(&mut batch).unwrap();

    let mut sampler = LlamaSampler::greedy();
    let mut respuesta = String::new();
    let mut decoder = encoding_rs::UTF_8.new_decoder();

    // Bucle de generación
    for i in 0..150 {
        // Muestrear el siguiente token
        let token = sampler.sample(&ctx, -1);
        sampler.accept(token);

        // La comprobación de fin de generación ahora es con token_eos()
        if token == model.token_eos() {
            break;
        }

        // Convertir el token a texto usando el decodificador
        let piece = model.token_to_piece(token, &mut decoder, false, None).unwrap_or_default();
        respuesta.push_str(&piece);

        // Preparar el siguiente batch para el nuevo token
        let mut gen_batch = LlamaBatch::new(1, 1);
        let pos = (last_index + 1 + i) as i32;
        gen_batch.add(token, pos, &[0], true).unwrap();
        ctx.decode(&mut gen_batch).unwrap();
    }

    CString::new(respuesta).unwrap().into_raw()
}

#[no_mangle]
pub extern "C" fn liberar_memoria(ptr: *mut c_char) {
    if ptr.is_null() { return; }
    unsafe { let _ = CString::from_raw(ptr); }
}