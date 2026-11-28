use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::sync::Mutex;
use llama_cpp_2::model::{LlamaModel, AddBos};
use llama_cpp_2::context::LlamaContext;
use llama_cpp_2::sampling::LlamaSampler;

static MODELO: Mutex<Option<LlamaModel>> = Mutex::new(None);

#[no_mangle]
pub extern "C" fn cargar_modelo(path: *const c_char) -> *mut c_char {
    let c_str = unsafe { CStr::from_ptr(path) };
    let path_str = match c_str.to_str() {
        Ok(s) => s,
        Err(_) => return CString::new("Error: Ruta invalida").unwrap().into_raw(),
    };

    match LlamaModel::load_from_file(path_str, Default::default()) {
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

    // Creamos el contexto (el espacio de trabajo de la IA)
    let mut ctx = model.new_context(Default::default()).unwrap();

    // Le pasamos el texto al modelo
    let tokens = model.str_to_token(prompt, AddBos::Always).unwrap();
    for token in tokens {
        ctx.eval(token).unwrap();
    }

    // Generamos la respuesta
    let mut sampler = LlamaSampler::greedy();
    let mut respuesta = String::new();

    for _ in 0..150 { // Máximo 150 palabras
        let token = sampler.sample(&ctx, -1);
        sampler.accept(token);
        
        if model.is_eog_token(token) { break; }
        
        let piece = model.token_to_str(token).unwrap();
        respuesta.push_str(&piece);
    }

    CString::new(respuesta).unwrap().into_raw()
}

#[no_mangle]
pub extern "C" fn liberar_memoria(ptr: *mut c_char) {
    if ptr.is_null() { return; }
    unsafe { let _ = CString::from_raw(ptr); }
}