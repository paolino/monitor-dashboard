{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    purescript-overlay = {
      url = "github:thomashoneyman/purescript-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs =
    {
      self,
      nixpkgs,
      purescript-overlay,
      flake-utils,
      ...
    }:
    flake-utils.lib.eachDefaultSystem (
      system:
      let
        pkgs = import nixpkgs {
          inherit system;
          overlays = [ purescript-overlay.overlays.default ];
        };
        imageTag = self.dirtyShortRev or self.shortRev or "unknown";
      in
      {
        devShells.default = pkgs.mkShell {
          buildInputs = [
            pkgs.purs
            pkgs.spago-unstable
            pkgs.purs-tidy-bin.purs-tidy-0_10_0
            pkgs.esbuild
            pkgs.nodejs_20
            pkgs.just
          ];
        };

        packages = {
          default = pkgs.stdenvNoCC.mkDerivation {
            name = "monitor-dashboard";
            src = ./.;
            nativeBuildInputs = [
              pkgs.purs
              pkgs.spago-unstable
              pkgs.esbuild
              pkgs.nodejs_20
            ];
            buildPhase = ''
              export HOME=$TMPDIR
              spago build
              spago bundle
            '';
            installPhase = ''
              mkdir -p $out
              cp dist/index.html $out/
              cp dist/style.css $out/
              cp dist/index.js $out/
            '';
          };

          docker = pkgs.dockerTools.buildImage {
            name = "ghcr.io/paolino/monitor-dashboard";
            tag = imageTag;
            copyToRoot = pkgs.buildEnv {
              name = "monitor-dashboard-root";
              paths = [
                pkgs.nginx
                pkgs.fakeNss
              ];
              pathsToLink = [
                "/bin"
                "/etc"
              ];
            };
            extraCommands = ''
              mkdir -p var/log/nginx var/cache/nginx tmp/nginx_client_body
              mkdir -p usr/share/nginx/html etc/nginx/conf.d
              cp ${self.packages.${system}.default}/index.html usr/share/nginx/html/
              cp ${self.packages.${system}.default}/style.css usr/share/nginx/html/
              cp ${self.packages.${system}.default}/index.js usr/share/nginx/html/
              cp ${./nginx.conf} etc/nginx/conf.d/default.conf
            '';
            config = {
              Cmd = [
                "nginx"
                "-g"
                "daemon off;"
              ];
              ExposedPorts = {
                "80/tcp" = { };
              };
            };
          };
        };
      }
    )
    // {
      imageTag = self.dirtyShortRev or self.shortRev or "unknown";
    };
}
