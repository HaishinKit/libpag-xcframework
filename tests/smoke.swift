import PAG

// Upstream constructs std::string(filePath): use an empty string, not a null pointer.
let invalid: [UInt8] = [0]
let missing = invalid.withUnsafeBytes { bytes in
    pag_file_load(bytes.baseAddress, bytes.count, "")
}
precondition(missing == nil)
print("libpag C API loaded")
