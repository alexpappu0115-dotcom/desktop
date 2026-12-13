use librustdesk::*;

#[cfg(not(target_os = "macos"))]
fn main() {}

#[cfg(target_os = "macos")]
fn main() {
    // Release LTO on Intel drops the API address unless this binary reads it.
    std::hint::black_box(hbb_common::config::desktop_api_pinned());
    std::hint::black_box(hbb_common::config::desktop_checkin_api());
    let args: Vec<String> = std::env::args().collect();
    crate::common::load_custom_client();
    if args.len() > 1 && args[1] == "--write-plists" {
        if let Err(e) = librustdesk::platform::write_plists() {
            eprintln!("Failed to write plists: {}", e);
            std::process::exit(1);
        }
        std::process::exit(0);
    }
    hbb_common::init_log(false, "service");
    crate::start_os_service();
}
