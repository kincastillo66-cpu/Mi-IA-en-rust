use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::sync::Mutex;
use std::path::Path;
use candle_core::quantized::gguf_file;
use std::fs::File;
use std::io::BufReader;

static MODELO_RUTA: Mutex<Option<String>> = Mutex::new(None);

#[no_mangle]
pub extern "C" fn cargar_modelo(path: *const c_char) -> *mut c_char {
    let c_str = unsafe { CStr::from_ptr(path) };
    let path_str = match c_str.to_str() {
        Ok(s) => s.to_string(),
        Err(_) => return CString::new("Error: Ruta invalida").unwrap().into_raw(),
    };

    let file_path = Path::new(&path_str);
    
    if !file_path.exists() {
        return CString::new("Error: El archivo no existe en esa ruta").unwrap().into_raw();
    }

    if file_path.extension().unwrap_or_default().to_str().unwrap_or("") != "gguf" {
        return CString::new("Error: El archivo debe ser de tipo .gguf").unwrap().into_raw();
    }

    // Intentar leer el archivo con Candle
    let mut file = match File::open(&path_str) {
        Ok(f) => BufReader::new(f),
        Err(e) => return CString::new(format!("Error al abrir archivo: {}", e)).unwrap().into_raw(),
    };

    // Leer el contenido GGUF para verificar que es un modelo válido
    match gguf_file::Content::read(&mut file) {
        Ok(content) => {
            let num_tensores = content.tensor_infos.len();
            
            let mut lock = MODELO_RUTA.lock().unwrap();
            *lock = Some(path_str.clone());

            let mensaje = format!(
                "¡Cerebro Candle cargado! Archivo: {}. Tensores: {}", 
                file_path.file_name().unwrap_or_default().to_string_lossy(),
                num_tensores
            );
            CString::new(mensaje).unwrap().into_raw()
        },
        Err(e) => {
            let mensaje = format!("Error al leer el modelo GGUF: {}", e);
            CString::new(mensaje).unwrap().into_raw()
        }
    }
}

#[no_mangle]
pub extern "C" fn liberar_memoria(ptr: *mut c_char) {
    if ptr.is_null() { return; }
    unsafe { let _ = CString::from_raw(ptr); }
}