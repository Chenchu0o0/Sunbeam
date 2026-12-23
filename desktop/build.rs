fn main() {
    println!("cargo:rerun-if-changed=assets/sunbeam.rc");
    println!("cargo:rerun-if-changed=assets/sunbeam.ico");
    #[cfg(windows)]
    {
        let _ = embed_resource::compile("assets/sunbeam.rc", embed_resource::NONE);
    }
}
