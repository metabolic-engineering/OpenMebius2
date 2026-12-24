classdef InstationaryTutorialIntegrationTest < matlab.unittest.TestCase
    methods (Test)
        function generatedSpectraRecoverKnownTCAFluxes(tc)
            root = string(fileparts(fileparts(mfilename("fullpath"))));
            addpath(fullfile(root,"src"),fullfile(root,"examples"));
            parent = string(tempname);
            mkdir(parent);
            tc.addTeardown(@() rmdir(parent,'s'));
            folder = fullfile(parent,"synthetic");
            sample = runInstationaryTutorial(folder,Iterations=1,Seed=42);
            tc.verifyEqual(sample.Summary.Case,["Exact";"Noisy"]);
            tc.verifyLessThan(max(sample.Summary.MaxMDVRoundTripError),1e-9);
            tc.verifyLessThan(sample.Summary.RSS(1),1e-6);
            tc.verifyLessThan(sample.Summary.MaxNetFluxError(1),1e-5);
            tc.verifyGreaterThan(sample.Summary.RSS(2),1);
            tc.verifyLessThan(sample.Summary.RSS(2),sample.Summary.Threshold95(2));
            tc.verifyEqual(sample.Summary.Threshold95,repmat(chi2inv(0.95,319),2,1),AbsTol=1e-9);

            % Recalculate from the saved MS sheets, including skew correction.
            project = openmebius.api.ProjectClient.open(folder);
            tc.verifyNumElements(project.getExperimentNames(),34);
            report = project.calculateMDV();
            tc.assertTrue(report.HasCalculatedMDV);
            batches = project.getBatches();
            tc.assertEqual(height(batches),2);
            mdv = sample.MDV;
            tc.verifySize(mdv,[391 7]);
            tc.verifyEqual(unique(mdv.Time_s),(0:5:80)');
            tc.verifyEqual(mdv.Noisy(mdv.Time_s==0),mdv.Truth(mdv.Time_s==0));
            tc.verifyGreaterThan(max(abs(mdv.Noisy-mdv.Truth)),0.01);
            columns = ["Truth","Noisy"];
            for j = 1:2
                ix = find(batches.id==sample.Summary.BatchID(j));
                names = string(batches.exp{ix});
                tc.verifyNumElements(names,17);
                expected = mdv.(columns(j));
                for k = 1:numel(names)
                    y = project.getMDVTable(names(k));
                    for label = unique(mdv.Fragment)'
                        rows = mdv.Time_s==(k-1)*5 & mdv.Fragment==label;
                        values = y{1:nnz(rows),label};
                        tc.verifyEqual(values,expected(rows),AbsTol=1e-9);
                        tc.verifyEqual(sum(values),1,AbsTol=1e-10);
                        tc.verifyGreaterThanOrEqual(min(values),0);
                    end
                end
                fit = project.getFitTable(batches.id(ix));
                tc.verifyEqual(sum(fit{:,5:3:end},'all','omitnan'), ...
                    sample.Summary.RSS(j),AbsTol=1e-8);
            end
        end
    end
end
