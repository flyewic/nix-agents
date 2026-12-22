# Shared test fixtures and mock option types.
{ lib }:
{
  fails = expr: !(builtins.tryEval (builtins.deepSeq expr expr)).success;

  dummySkill = ../README.md;

  sampleMcp = {
    docs = {
      command = "npx";
      args = [
        "-y"
        "@example/docs-mcp"
      ];
      env = {
        "LOG.LEVEL" = "warn";
      };
    };
    remoteApi = {
      url = "https://mcp.example.com/sse";
      headers = {
        "Content-Type" = "application/json";
        "X Custom" = "ok";
      };
      disabled = true;
    };
  };

  hjemFileType = lib.types.attrsOf (
    lib.types.submodule {
      options = {
        text = lib.mkOption {
          type = lib.types.nullOr lib.types.lines;
          default = null;
        };
        source = lib.mkOption {
          type = lib.types.nullOr lib.types.path;
          default = null;
        };
        type = lib.mkOption {
          type = lib.types.str;
          default = "symlink";
        };
      };
    }
  );

  hmFileType = lib.types.attrsOf (
    lib.types.submodule {
      options = {
        text = lib.mkOption {
          type = lib.types.nullOr lib.types.lines;
          default = null;
        };
        source = lib.mkOption {
          type = lib.types.nullOr lib.types.path;
          default = null;
        };
      };
    }
  );
}
