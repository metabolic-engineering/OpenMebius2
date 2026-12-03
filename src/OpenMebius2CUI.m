function project = OpenMebius2CUI(projectDirectory, options)
%OPENMEBIUS2CUI Guide project setup, input editing, steady-state MFA, and replay.
%   OpenMebius2CUI starts an interactive command-window session.
%   p = OpenMebius2CUI(directory) opens an existing project and returns its API
%   client on exit. Type ? for help, :back to cancel a form, :quit to exit.
arguments
    projectDirectory (1, 1) string = ""
    options.InputFcn (1, 1) function_handle = @readConsole
    options.OutputFcn (1, 1) function_handle = @(text) fprintf('%s\n', text)
    options.TemplateRoot (1, 1) string = ...
        string(fullfile(fileparts(fileparts(mfilename('fullpath'))), 'model'))
end
io = openmebius.presentation.cli.InputPrompter( ...
    options.InputFcn, options.OutputFcn);
application = openmebius.presentation.cli.ConsoleApplication(io, options.TemplateRoot);
project = application.run(projectDirectory);
end

function value = readConsole(prompt)
value = input(char(prompt), 's');
end
