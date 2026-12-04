classdef ResultSankeyBuilderTest < matlab.unittest.TestCase
    methods (TestMethodSetup)
        function addPaths(testCase)
            root = fileparts(fileparts(mfilename('fullpath')));
            testCase.applyFixture(matlab.unittest.fixtures.PathFixture(fullfile(root, 'src')));
        end
    end
    methods (Test)
        function mapsSignedBoundaryFlowsAndExcludesInternalReactions(testCase)
            data = openmebius.application.result.ResultSankeyBuilder.build(testCase.fluxes());
            testCase.verifyEqual(data.Values, [10; 3; 2; 0.5]);
            testCase.verifyEqual(data.Direction, ["in"; "out"; "out"; "out"]);
            testCase.verifyEqual(data.ReactionIDs, ["uptake"; "secretion"; "reversible"; "biomass"]);
            testCase.verifyEqual(data.Sources, [2; 1; 1; 1]);
            testCase.verifyEqual(data.Targets, [1; 3; 4; 5]);
        end
        function convertsBiomassAndExchangeToCommonCarbonUnits(testCase)
            metabolites = table(["Subs_Glc"; "Subs_Ace"; "Subs_CO2"; "Pyr"; "AcCoA"], ...
                {6; 2; 1; 3; 2}, 'VariableNames', {'Metabolite', 'Carbon'});
            biomass = table(["Pyr"; "AcCoA"], [4; 2], 'VariableNames', {'Precursor', 'Biomass'});
            data = openmebius.application.result.ResultSankeyBuilder.build(testCase.fluxes(), ...
                Basis = "carbon", Metabolites = metabolites, Biomass = biomass);
            testCase.verifyEqual(data.Values, [60; 6; 2; 8]);
            testCase.verifyEqual(data.Basis, "carbon");
        end
        function countsRepeatedExternalSpeciesAndNetExchange(testCase)
            flows = table(["Subs_A + Subs_A --> A"; "Subs_B + B --> Subs_B + C"], [2; 8], ...
                'VariableNames', {'Reaction', 'Flux'}, 'RowNames', {'r1', 'r2'});
            data = openmebius.application.result.ResultSankeyBuilder.build(flows);
            testCase.verifyEqual(data.Values, 4);
            testCase.verifyEqual(data.Direction, "in");
        end
        function handlesZeroAndUnavailableFlows(testCase)
            flows = testCase.fluxes(); flows.Flux(:) = 0;
            data = openmebius.application.result.ResultSankeyBuilder.build(flows);
            testCase.verifyEmpty(data.Values);
            testCase.verifyNotEmpty(data.EmptyMessage);
            flows.Flux(1) = NaN;
            testCase.verifyError(@() openmebius.application.result.ResultSankeyBuilder.build(flows), ...
                'OpenMebius2:Sankey:MissingFlux');
        end
        function rejectsMissingCarbonInsteadOfAssumingZero(testCase)
            testCase.verifyError(@() openmebius.application.result.ResultSankeyBuilder.build( ...
                testCase.fluxes(), Basis = "carbon"), 'OpenMebius2:Sankey:MissingCarbon');
            flows = testCase.fluxes(); flows = flows(end, :);
            testCase.verifyError(@() openmebius.application.result.ResultSankeyBuilder.build( ...
                flows, Basis = "carbon"), 'OpenMebius2:Sankey:MissingBiomass');
        end
        function omitsZeroCarbonSpecies(testCase)
            flows = table("Subs_X --> X", 4, 'VariableNames', {'Reaction', 'Flux'}, 'RowNames', {'x'});
            metabolites = table("Subs_X", 0, 'VariableNames', {'Metabolite', 'Carbon'});
            data = openmebius.application.result.ResultSankeyBuilder.build(flows, ...
                Basis = "carbon", Metabolites = metabolites);
            testCase.verifyEmpty(data.Values);
        end
    end
    methods (Static, Access = private)
        function flows = fluxes()
            flows = table(["Subs_Glc --> G6P"; "AcCoA --> Subs_Ace"; ...
                "Subs_CO2 <=> CO2"; "G6P --> F6P"; ""], [10; 3; -2; 100; 0.5], ...
                'VariableNames', {'Reaction', 'Flux'}, ...
                'RowNames', {'uptake', 'secretion', 'reversible', 'internal', 'biomass'});
        end
    end
end
