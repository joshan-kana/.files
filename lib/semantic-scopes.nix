{ lib }:

let
  nativePrefixes = [
    [ "services" ]
    [ "programs" ]
    [ "virtualisation" ]
    [ "networking" ]
    [ "hardware" ]
    [ "security" ]
    [ "xdg" ]
    [
      "wayland"
      "windowManager"
    ]
    [
      "xsession"
      "windowManager"
    ]
  ];

  commonArgs = {
    system = {
      config = false;
      inputs = false;
      modulesPath = false;
      pkgs = false;
    };
    home = {
      config = false;
      darwinConfig = false;
      modulesPath = false;
      osConfig = false;
      pkgs = false;
    };
  };

  moduleKeys = [
    "_file"
    "config"
    "disabledModules"
    "imports"
    "options"
    "scopeOptions"
    "__scopeOptionOverrides"
    "scopeEdits"
  ];

  reservedChildNames = moduleKeys ++ [
    "enable"
    "children"
  ];

  validateScope =
    path: scope:
    let
      invalidChildren = builtins.filter (
        name: builtins.hasAttr name scope && lib.isFunction scope.${name}
      ) reservedChildNames;
      scopeName = if path == [ ] then "<root>" else lib.concatStringsSep "." path;
    in
    if invalidChildren == [ ] then
      scope
    else
      throw "Semantic scope ${scopeName} uses reserved child scope name(s): ${lib.concatStringsSep ", " invalidChildren}";

  callScope =
    scopeModule: args:
    let
      expected = lib.functionArgs scopeModule;
      supplied = lib.filterAttrs (name: _: builtins.hasAttr name expected) args;
      scope = scopeModule (
        supplied
        // lib.optionalAttrs (expected ? scopeConfig) {
          scopeConfig = args.scopeConfig or resolvedScopeConfig;
        }
      );
      rawDeclarations = scope.scopeOptions or { };
      declarations =
        if builtins.isAttrs rawDeclarations then
          rawDeclarations
        else
          throw "scopeOptions must be an attribute set of lib.mkOption declarations.";
      invalid = builtins.attrNames (lib.filterAttrs (_: option: !lib.isOption option) declarations);
      resolvedScopeConfig =
        (lib.evalModules {
          modules = [
            {
              options = declarations;
              config = scope.__scopeOptionOverrides or { };
            }
          ];
        }).config;
    in
    if invalid != [ ] then
      throw "scopeOptions entries must be lib.mkOption declarations: ${lib.concatStringsSep ", " invalid}"
    else if declarations != { } && !(expected ? scopeConfig) then
      throw "Semantic scopes declaring scopeOptions must accept the scopeConfig argument."
    else
      scope;

  hasHomeBranch = scope: builtins.hasAttr "home" scope && lib.isFunction scope.home;

  scopeChildren =
    scope:
    lib.filterAttrs (_: value: lib.isFunction value) (
      builtins.removeAttrs scope (moduleKeys ++ [ "enable" ] ++ lib.optional (hasHomeBranch scope) "home")
    );

  scopeForContext =
    context: projectHomeBranches: path: scope: args:
    if context == "home" && projectHomeBranches then
      if hasHomeBranch scope then validateScope path (callScope scope.home args) else { }
    else
      scope;

  scopeOverride =
    context: path: suffix: args:
    let
      osConfig = args.osConfig or null;
      hostConfig =
        if context == "system" then
          args.config
        else if builtins.isAttrs osConfig && osConfig ? my.scopes then
          osConfig
        else
          args.config;
    in
    if path == [ ] || !(hostConfig ? my.scopes) then
      null
    else
      lib.attrByPath (path ++ suffix) null hostConfig.my.scopes;

  scopeConfig =
    context: projectHomeBranches: parentEnabled: parentChildEnabled: path: scopeModule: args: edits:
    let
      scope = validateScope path (callScope scopeModule args);
      contextScope = scopeForContext context projectHomeBranches path scope args;
      configuredEnable = scopeOverride context path [ "enable" ] args;
      ownEnabled =
        if configuredEnable != null then configuredEnable else scope.enable or parentChildEnabled;
      enabled = parentEnabled && ownEnabled;
      configuredChildEnable = scopeOverride context path [ "children" "enable" ] args;
      childEnabled = if configuredChildEnable != null then configuredChildEnable else true;
      name = if path == [ ] then null else lib.last path;
      homeBranch = hasHomeBranch scope;
      children = scopeChildren scope;
      activeEdits =
        if path == [ ] then
          lib.mapAttrsToList (
            source: child:
            let
              childScope = callScope child args;
              configured = scopeOverride context [ source ] [ "enable" ] args;
              sourceEnabled =
                enabled && (if configured != null then configured else childScope.enable or childEnabled);
            in
            {
              node = childScope.scopeEdits or { };
              inherit sourceEnabled;
            }
          ) children
        else
          edits;
      allowedEditTargets =
        (builtins.attrNames children)
        ++ (
          if path == [ ] then
            builtins.attrNames (args.moduleRegistry or { })
          else
            builtins.attrNames (args.options or { })
        )
        ++ [
          "config"
          "home"
        ];
      invalidEdits = lib.unique (
        lib.concatMap (
          edit:
          builtins.filter (name: !(builtins.elem name allowedEditTargets)) (builtins.attrNames edit.node)
        ) activeEdits
      );
      checkedEdits =
        if invalidEdits == [ ] then
          activeEdits
        else
          throw "Unknown semantic scope edit target(s) at ${
            if path == [ ] then "<root>" else lib.concatStringsSep "." path
          }: ${lib.concatStringsSep ", " invalidEdits}";
      editConfigs = map (
        edit:
        let
          native = builtins.removeAttrs edit.node (
            moduleKeys
            ++ [ "home" ]
            ++ builtins.attrNames children
            ++ lib.optionals (path == [ ]) (builtins.attrNames (args.moduleRegistry or { }))
          );
        in
        lib.mkIf edit.sourceEnabled (
          lib.mkMerge [
            (edit.node.config or { })
            native
          ]
        )
      ) checkedEdits;
      editHomes = builtins.filter (edit: builtins.hasAttr "home" edit.node) checkedEdits;
      directConfig =
        if context == "home" && projectHomeBranches then
          builtins.removeAttrs contextScope ([ "enable" ] ++ moduleKeys)
        else
          builtins.removeAttrs scope (
            [ "enable" ] ++ builtins.attrNames children ++ moduleKeys ++ lib.optional homeBranch "home"
          );
      nativeMatches =
        if name == null then
          [ ]
        else
          builtins.filter (
            prefix:
            let
              modulePath = prefix ++ [ name ];
            in
            lib.hasAttrByPath modulePath directConfig
            && lib.hasAttrByPath (modulePath ++ [ "enable" ]) args.options
          ) nativePrefixes;
      nativeEnable =
        if builtins.length nativeMatches == 1 then
          lib.setAttrByPath (
            (builtins.head nativeMatches)
            ++ [
              name
              "enable"
            ]
          ) (lib.mkDefault true)
        else
          { };
      homeConfig =
        lib.optionalAttrs
          (
            context == "system"
            && (homeBranch || editHomes != [ ])
            && builtins.hasAttr "home-manager" args.options
            && builtins.hasAttr "sharedModules" args.options.home-manager
          )
          {
            # This is already the selected Home Manager branch, so do not project again.
            home-manager.sharedModules =
              lib.optional homeBranch (mkScopeModule "home" false enabled path scope.home)
              ++ map (
                edit: mkScopeModule "home" false (enabled && edit.sourceEnabled) path edit.node.home
              ) editHomes;
          };
      childConfigs = lib.mapAttrsToList (
        childName: child:
        scopeConfig context projectHomeBranches enabled childEnabled (path ++ [ childName ]) child args (
          lib.concatMap (
            edit:
            lib.optional (builtins.hasAttr childName edit.node) {
              node = edit.node.${childName};
              inherit (edit) sourceEnabled;
            }
          ) checkedEdits
        )
      ) children;
      stateConfig =
        lib.optionalAttrs (path != [ ] && lib.hasAttrByPath [ "my" "resolvedScopes" ] args.options)
          {
            my.resolvedScopes = lib.setAttrByPath path {
              enable = enabled;
              scopeOptions = scope.scopeOptions or { };
            };
          };
    in
    lib.mkMerge (
      [
        stateConfig
        (lib.mkIf enabled (
          lib.mkMerge (
            [
              (contextScope.config or { })
              nativeEnable
              directConfig
              homeConfig
            ]
            ++ editConfigs
          )
        ))
      ]
      ++ childConfigs
    );

  collectNativeOptionModules =
    context: projectHomeBranches: path: scope: args:
    let
      collectArgs = args // {
        __semanticCollectingOptions = true;
      };
    in
    lib.concatLists (
      lib.mapAttrsToList (
        childName: child:
        let
          childPath = path ++ [ childName ];
          childScope = validateScope childPath (callScope child collectArgs);
          childContext = scopeForContext context projectHomeBranches childPath childScope collectArgs;
          ownOptions = childContext.options or { };
        in
        lib.optional (builtins.attrNames ownOptions != [ ]) { options = ownOptions; }
        ++ collectNativeOptionModules context projectHomeBranches childPath childScope collectArgs
      ) (scopeChildren scope)
    );

  extendScope =
    scope: additions:
    let
      invalid = builtins.attrNames (lib.filterAttrs (_: value: !lib.isFunction value) additions);
    in
    if invalid != [ ] then
      throw "Semantic scope extensions must be scope functions: ${lib.concatStringsSep ", " invalid}"
    else
      lib.setFunctionArgs (
        args:
        let
          inherited = callScope scope args;
          overlap = builtins.attrNames (builtins.intersectAttrs inherited additions);
        in
        if overlap != [ ] then
          throw "Semantic scope extension already exists: ${lib.concatStringsSep ", " overlap}"
        else
          inherited // additions
      ) (lib.functionArgs scope);

  editScope =
    scope: edits:
    lib.setFunctionArgs
      (
        args:
        let
          inherited = callScope scope args;
          # Option collection runs before the host schema exists, so especially
          # skip edit targets that would query args.options.
          collectingOptions = args.__semanticCollectingOptions or false;
          localOptions = inherited.scopeOptions or { };
          localOptionNames = builtins.attrNames localOptions;
          localEdits = lib.filterAttrs (name: _: builtins.elem name localOptionNames) edits;
          structuralEdits = builtins.removeAttrs edits localOptionNames;
          effectiveEdits =
            if collectingOptions then
              lib.filterAttrs (name: _: builtins.hasAttr name inherited) structuralEdits
            else
              structuralEdits;
        in
        inherited
        // builtins.mapAttrs (
          name: edit:
          let
            hasChild = builtins.hasAttr name inherited;
            child = inherited.${name} or null;
            isDeclaredOption =
              !hasChild && builtins.hasAttr name (args.options or { }) && lib.isOption args.options.${name};
          in
          if isDeclaredOption then
            edit
          else if !hasChild then
            throw "Unknown semantic scope edit target '${name}'."
          else if !lib.isFunction child then
            throw "Semantic scope edit target '${name}' is not a child scope or declared option."
          else if builtins.isAttrs edit then
            editScope child edit
          else if lib.isFunction edit then
            lib.setFunctionArgs
              (
                childArgs:
                let
                  previous = callScope child childArgs;

                  changes = callScope edit (
                    childArgs
                    // {
                      inherited = previous;
                      inherit lib;
                    }
                  );
                in
                lib.recursiveUpdate previous changes
                # Merge Home Manager modules as modules, rather than replacing the inherited function.
                // lib.optionalAttrs (hasHomeBranch previous && hasHomeBranch changes) {
                  home = _: {
                    imports = [
                      previous.home
                      changes.home
                    ];
                  };
                }
              )
              (
                (lib.functionArgs child)
                // builtins.removeAttrs (lib.functionArgs edit) [
                  "inherited"
                  "lib"
                ]
                // {
                  __semanticCollectingOptions = false;
                }
              )
          else
            throw "Semantic scope edit '${name}' must be a nested scope set or editor function."
        ) effectiveEdits
        // lib.optionalAttrs (localEdits != { }) {
          __scopeOptionOverrides = (inherited.__scopeOptionOverrides or { }) // localEdits;
        }
      )
      (
        (lib.functionArgs scope)
        // {
          options = false;
          __semanticCollectingOptions = false;
        }
      );

  mkScopeModule =
    context: projectHomeBranches: parentEnabled: path: scopeModule:
    let
      expected = lib.functionArgs scopeModule;
      wrapperArgs =
        builtins.removeAttrs expected [
          "scopeConfig"
          "__semanticCollectingOptions"
        ]
        // commonArgs.${context}
        // {
          lib = false;
          options = false;
        };
      wrapper =
        args:
        let
          scope = validateScope path (callScope scopeModule args);
          contextScope = scopeForContext context projectHomeBranches path scope args;
          collectionScope = validateScope path (
            callScope scopeModule (args // { __semanticCollectingOptions = true; })
          );
        in
        {
          imports =
            (contextScope.imports or [ ])
            ++ collectNativeOptionModules context projectHomeBranches path collectionScope args;
          options = contextScope.options or { };
          disabledModules = contextScope.disabledModules or [ ];
          config = scopeConfig context projectHomeBranches parentEnabled true path scopeModule args [ ];
        }
        // lib.optionalAttrs (scope ? _file) { inherit (scope) _file; };
    in
    lib.setFunctionArgs wrapper wrapperArgs;
in
rec {
  inherit
    editScope
    extendScope
    ;

  rootModule = scope: mkScopeModule "system" false true [ ] scope;
  systemModule = name: scope: mkScopeModule "system" false true [ name ] scope;
  homeModule = name: scope: mkScopeModule "home" true true [ name ] scope;
  systemModules = scopes: { imports = builtins.attrValues (builtins.mapAttrs systemModule scopes); };
  homeModules = scopes: { imports = builtins.attrValues (builtins.mapAttrs homeModule scopes); };
}
