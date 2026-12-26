classdef EcoliInstationaryTutorialIntegrationTest < matlab.unittest.TestCase
    methods (Test)
        function generatedSpectraRecoverSimulatedEcoliMDVs(tc)
            root = string(fileparts(fileparts(mfilename("fullpath"))));
            addpath(fullfile(root,"src"),fullfile(root,"examples"));
            parent = string(tempname);
            mkdir(parent);
            tc.addTeardown(@() rmdir(parent,'s'));
            folder = fullfile(parent,"synthetic");
            cap = 10;
            sample = runEcoliInstationaryTutorial(folder,Fit=false,ExchangeCap=cap,Seed=42);
            tc.verifyEmpty(sample.Summary);
            tc.verifyEqual(height(sample.PoolSizes),24);
            tc.verifyGreaterThan(min(sample.PoolSizes.Turnover_s),0);

            % Capping exchanges keeps every net flux of the source fit.
            d = sample.DirectionalFluxes;
            names = d.Direction;
            rev = find(endsWith(names,"_rev"));
            [~,fwd] = ismember(erase(names(rev),"_rev"),names);
            tc.verifyLessThanOrEqual(max(min(d.Truth(fwd),d.Truth(rev))),cap+1e-9);
            tc.verifyEqual(d.Truth(fwd)-d.Truth(rev),d.SourceFit(fwd)-d.SourceFit(rev),AbsTol=1e-8);
            single = setdiff(1:height(d),[fwd;rev]);
            tc.verifyEqual(d.Truth(single),d.SourceFit(single),AbsTol=1e-8);

            mdv = sample.MDV;
            times = unique(mdv.Time_s);
            tc.verifyEqual(times(1),0);
            tc.verifyEqual(mdv.Noisy(mdv.Time_s==0),mdv.Truth(mdv.Time_s==0));
            tc.verifyEqual(mdv.Truth(mdv.Time_s==0 & mdv.MassShift==0), ...
                ones(nnz(mdv.Time_s==0 & mdv.MassShift==0),1),AbsTol=1e-12);
            tc.verifyGreaterThan(max(abs(mdv.Noisy-mdv.Truth)),0.01);

            % Recalculate from the saved MS sheets, including skew correction.
            project = openmebius.api.ProjectClient.open(folder);
            tc.verifyNumElements(project.getExperimentNames(),2*numel(times));
            report = project.calculateMDV();
            tc.assertTrue(report.HasCalculatedMDV);
            batches = project.getBatches();
            tc.assertEqual(height(batches),2);
            tc.verifyTrue(all(project.validate().IsValid));
            columns = ["Truth","Noisy"];
            for j = 1:2
                names = string(batches.exp{j});
                tc.verifyNumElements(names,numel(times));
                expected = mdv.(columns(j));
                for k = 1:numel(names)
                    y = project.getMDVTable(names(k));
                    for label = unique(mdv.Fragment)'
                        rows = mdv.Time_s==times(k) & mdv.Fragment==label;
                        values = y{1:nnz(rows),label};
                        tc.verifyEqual(values,expected(rows),AbsTol=1e-9);
                        tc.verifyEqual(sum(values),1,AbsTol=1e-10);
                        tc.verifyGreaterThanOrEqual(min(values),0);
                    end
                end
            end
        end
    end
end
