function output = runCuiTutorial(destination)
%RUNCUITUTORIAL Exercise every CUI stage with the existing WT ecoli workbook.
% Used by integration tests; all calculations use the real public API.
root = string(fileparts(fileparts(fileparts(mfilename('fullpath')))));
directory = fullfile(destination,'CUI project');
script = fullfile(destination,'replay_cui.m');
transcript = fixtures.ConsoleTranscript([ ...
    "1";"1";directory;"CUI tutorial";"test";"Escherichia coli";"1"; ...
    "1";fullfile(root,'tutorial/ecoli/experiments/WT_ecoli.xlsx'); ...
    "2";"1";"";"";"";"y"; ... % information, preserve tutorial values
    "3";"1";"3";"";"y"; ... % glucose uptake
    "4";"2";"CUI [1]Glc";"6";"";"";"y"; ... % new purity definition
    "4";"1";"1";"3";"";"";"y"; ... % glucose mixture, preserve tutorial values
    "5";"1"; ... % MDV and display
    "6";"tutorial fit";"two-start CUI verification";"all"; ...
    "2";"60";"1";"";"";"n";"n";"1";"42";"y"; ...
    "7";"y"; ... % real MFA
    "8";"1";"n"; ... % flux and MDV fit
    "9";"all";script;"42"; ... % export
    "0"]);
p = OpenMebius2CUI(InputFcn=@(prompt) transcript.read(prompt), ...
    OutputFcn=@(text) transcript.write(text), ...
    TemplateRoot=fullfile(root,'tutorial/ecoli'));
output = struct('Project',p,'Transcript',transcript,'ScriptFile',script);
end
