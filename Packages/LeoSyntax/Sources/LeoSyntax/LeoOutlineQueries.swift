import Foundation

/// Outline (tags) queries for grammars whose upstream `tags.scm` is missing or too coarse
/// for a symbol list. Each pattern captures the declaration as `@definition.<kind>` and the
/// declared name as `@name`; the kinds are the ones `LeoSymbolKind` in LeoKit badges.
enum LeoOutlineQueries {
    /// Replaces the grammar's own tags query: upstream Swift tags files every struct, enum
    /// and extension as a class and has no enum cases.
    static let swift = """
    (class_declaration declaration_kind: "struct" name: (type_identifier) @name) @definition.struct
    (class_declaration declaration_kind: "enum" name: (type_identifier) @name) @definition.enum
    (class_declaration declaration_kind: "class" name: (type_identifier) @name) @definition.class
    (class_declaration declaration_kind: "actor" name: (type_identifier) @name) @definition.class
    (class_declaration declaration_kind: "extension" name: (_) @name) @definition.extension
    (protocol_declaration name: (type_identifier) @name) @definition.interface
    (typealias_declaration name: (type_identifier) @name) @definition.type

    (source_file (function_declaration name: (simple_identifier) @name) @definition.function)
    [
      (class_body (function_declaration name: (simple_identifier) @name) @definition.method)
      (enum_class_body (function_declaration name: (simple_identifier) @name) @definition.method)
      (protocol_body (protocol_function_declaration name: (simple_identifier) @name) @definition.method)
    ]
    (init_declaration "init" @name) @definition.method
    (deinit_declaration "deinit" @name) @definition.method
    (subscript_declaration "subscript" @name) @definition.method

    [
      (source_file (property_declaration (pattern (simple_identifier) @name)) @definition.property)
      (class_body (property_declaration (pattern (simple_identifier) @name)) @definition.property)
      (enum_class_body (property_declaration (pattern (simple_identifier) @name)) @definition.property)
      (protocol_body (protocol_property_declaration (pattern (simple_identifier) @name)) @definition.property)
    ]
    (enum_entry name: (simple_identifier) @name) @definition.constant
    """

    /// Zig has no upstream tags query.
    static let zig = """
    (source_file (variable_declaration . (identifier) @name . (struct_declaration)) @definition.struct)
    (source_file (variable_declaration . (identifier) @name . (union_declaration)) @definition.struct)
    (source_file (variable_declaration . (identifier) @name . (enum_declaration)) @definition.enum)
    (source_file (variable_declaration . (identifier) @name) @definition.constant)
    (source_file (function_declaration name: (identifier) @name) @definition.function)
    [
      (struct_declaration (function_declaration name: (identifier) @name) @definition.method)
      (union_declaration (function_declaration name: (identifier) @name) @definition.method)
      (enum_declaration (function_declaration name: (identifier) @name) @definition.method)
    ]
    """

    /// Replaces upstream Go tags, which only mark types, functions and call references.
    static let go = """
    (function_declaration name: (identifier) @name) @definition.function
    (method_declaration name: (field_identifier) @name) @definition.method
    (type_spec name: (type_identifier) @name type: (struct_type)) @definition.struct
    (type_spec name: (type_identifier) @name type: (interface_type)) @definition.interface
    (type_spec name: (type_identifier) @name) @definition.type
    (source_file (const_declaration (const_spec name: (identifier) @name)) @definition.constant)
    (source_file (var_declaration (var_spec name: (identifier) @name)) @definition.property)
    """

    /// Added after the JavaScript tags (TypeScript is a superset of JavaScript), which cover
    /// classes, methods and functions.
    static let typeScriptAdditions = """
    (interface_declaration name: (type_identifier) @name) @definition.interface
    (abstract_class_declaration name: (type_identifier) @name) @definition.class
    (enum_declaration name: (identifier) @name) @definition.enum
    (type_alias_declaration name: (type_identifier) @name) @definition.type
    (internal_module name: (identifier) @name) @definition.module
    (function_signature name: (identifier) @name) @definition.function
    (abstract_method_signature name: (property_identifier) @name) @definition.method
    (interface_body (method_signature name: (property_identifier) @name) @definition.method)
    (interface_body (property_signature name: (property_identifier) @name) @definition.property)
    """
}
