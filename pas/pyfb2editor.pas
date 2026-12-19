{ This file was automatically created by Lazarus. Do not edit!
  This source is only used to compile and install the package.
 }

unit pyfb2editor;

{$warn 5023 off : no warning about unused units}
interface

uses
  fb2_inline, fb2_clone, fb2_writer, fb2_edit, fb2blocklist, fb2blockeditors, 
  fb2bookeditor, LazarusPackageIntf;

implementation

procedure Register;
begin
end;

initialization
  RegisterPackage('pyfb2editor', @Register);
end.
