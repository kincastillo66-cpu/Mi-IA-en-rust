use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::sync::Mutex;
use std::path::Path;

static MODELO_RUTA: Mutex<Option<String>> = Mutex::new(None);

#[no_mangle]
pub extern "C" fn cargar_modelo(path: *const c_char) -> *mut c_char {
    let c_str = unsafe { CStr::from_ptr(path) };
    let path_str = match c_str.to_str() {
        Ok(s) => s.to_string(),
        Err(_) => return CString::new("Error: Ruta invalida").unwrap().into_raw(),
    };

    let file_path = Path::new(&path_str);
    
    // Validar que el archivo exista
    if !file_path.exists() {
        return CString::new("Error: El archivo no existe en esa ruta").unwrap().into_raw();
    }

    // Validar que sea .gguf
    if file_path.extension().unwrap_or_default().to_str().unwrap_or("") != "gguf" {
        return CString::new("Error: El archivo debe ser de tipo .gguf").unwrap().into_raw();
    }

    let mut lock = MODELO_RUTA.lock().unwrap();
    *lock = Some(path_str.clone());

    let mensaje = format!("Modelo .gguf validado y listo: {}", file_path.file_name().unwrap_or_default().to_string_lossy());
    CString::new(mensaje).unwrap().into_raw()
}

#[no_mangle]
pub extern "C" fn liberar_memoria(ptr: *mut c_char) {
    if ptr.is_null() { return; }
    unsafe { let _ = CString::from_raw(ptr); }
}