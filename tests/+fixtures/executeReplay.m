function output = executeReplay(scriptFile)
%EXECUTEREPLAY Run a generated script in an isolated function workspace.
run(scriptFile);
output = struct('Project',p,'BatchIDs',batchIDs,'FluxTables',{fluxTables}, ...
    'FitTables',{fitTables},'RSS',RSS);
end
