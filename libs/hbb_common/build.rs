fn main() {
    // "Generic" build: no server preset, no locked settings (see src/config.rs).
    println!("cargo:rerun-if-env-changed=DESKTOP_GENERIC");
    println!("cargo:rustc-check-cfg=cfg(desktop_generic)");
    if std::env::var("DESKTOP_GENERIC").map_or(false, |v| !v.is_empty()) {
        println!("cargo:rustc-cfg=desktop_generic");
    }
    let out_dir = format!("{}/protos", std::env::var("OUT_DIR").unwrap());

    std::fs::create_dir_all(&out_dir).unwrap();

    protobuf_codegen::Codegen::new()
        .pure()
        .out_dir(out_dir)
        .inputs(["protos/rendezvous.proto"])
        .include("protos")
        .customize(protobuf_codegen::Customize::default().tokio_bytes(true))
        .run()
        .expect("Codegen failed.");
}
