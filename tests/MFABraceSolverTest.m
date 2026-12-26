classdef MFABraceSolverTest < matlab.unittest.TestCase
    methods (TestMethodSetup)
        function addPaths(~)
            root = fileparts(fileparts(mfilename('fullpath')));
            addpath(fullfile(root, 'src'), fullfile(root, 'tests'));
        end
    end

    methods (Test)

        function profileReoptimizesNuisanceEfflux(testCase)
            obj = testCase.effluxObjective();
            % Profiling v1 allows v2 to move by half the displacement.
            [r,info] = openmebius.mfa.BraceFluxProfile.interval(obj,[0.35;0.45],[1 0],DeltaRSS=1.5);
            testCase.verifyTrue(info.converged);
            testCase.verifyEqual([r.Lower r.Upper],[0.25 0.45],AbsTol=1e-5);
            testCase.verifyEqual(squeeze(info.witnessFlux(2,1,:)),[0.40;0.50],AbsTol=1e-5);
        end

        function gridSearchRefitsNuisanceEffluxAtEachPoint(testCase)
            % The profile of v1 is 150*(v1-0.35)^2, so DeltaRSS 1.5 gives
            % [0.25, 0.45]. Keeping v2 fixed would give 200*(v1-0.35)^2.
            obj = testCase.effluxObjective();
            brace = openmebius.mfa.SteadyStateOptions(Algorithm="brace");
            base = testCase.fit(obj, brace);
            testCase.assertEqual(base.Flux, [0.35; 0.45], AbsTol=1e-5);
            % Batch refits skip the certificate, as configured for BRACE.
            refitOptions = brace.withoutBraceVerification();
            grid = openmebius.mfa.GridSearchConfidenceIntervalSettings(IterationCount=1, ...
                ExecutionMode=openmebius.mfa.GridSearchExecutionMode.Serial);
            settings = openmebius.mfa.ConfidenceIntervalSettings(Enabled=true, ...
                Method=openmebius.mfa.ConfidenceIntervalMethod.GridSearch, ...
                GridSearchSettings=grid);
            result = openmebius.mfa.ConfidenceIntervalWorkflow().run(settings, ...
                [0.35; 0.45], base.Flux, true, obj.Problem, obj.RightHandSide, ...
                zeros(0, 2), @(~, ~) [], ProfileIterationFunction=@refit, ...
                GridSearchProfileFluxIndices=1, ...
                GridSearchObjectiveThreshold=base.ObjectiveValue + 1.5, ...
                GridSearchBestObjective=base.ObjectiveValue);
            testCase.assertFalse(result.IsError, result.ErrorMessage);
            testCase.verifyEqual([result.LowerBounds result.UpperBounds], ...
                [0.25 0.45], AbsTol=2e-3);
            profile = result.Output.profile;
            testCase.verifyEqual(size(profile.MinimumSumOfSquares, 3), 1);
            v1 = profile.FixedFluxValues(:);
            testCase.verifyGreaterThan(numel(v1), 5);
            testCase.verifyEqual(profile.MinimumSumOfSquares(:), ...
                150*(v1-0.35).^2, AbsTol=1e-5, RelTol=1e-5);

            function refitted = refit(~, Aeq, beq, start)
                refitted = testCase.fit(obj, refitOptions, LinearEqualityMatrix=Aeq, ...
                    LinearEqualityRightHandSide=beq, InitialIndependentValues=start);
            end
        end

        function monteCarloRefitsEachPerturbedSampleGlobally(testCase)
            % For MDV m the fit is v = [2*m1+m2-0.1; m1+2*m2+0.1]/3.
            refitOptions = openmebius.mfa.SteadyStateOptions(Algorithm="brace") ...
                .withoutBraceVerification();
            settings = openmebius.mfa.MonteCarloConfidenceIntervalSettings( ...
                IterationCount=12, StandardDeviation=0.05, ...
                Procedure=openmebius.mfa.MonteCarloOptimizationProcedure.SingleRun);
            previous = rng(11, "twister");
            testCase.addTeardown(@() rng(previous));
            result = openmebius.mfa.MonteCarloConfidenceIntervalSolver().solve( ...
                [0.35; 0.45], 2, settings, @refit, zeros(0, 2), UseParallel=false);
            m = reshape(result.PerturbedMDVs, 2, []);
            expected = [2*m(1,:)+m(2,:)-0.1; m(1,:)+2*m(2,:)+0.1] / 3;
            testCase.assertTrue(all(expected > 0 & expected < 1, "all"));
            testCase.verifyEqual(result.Fluxes, expected, AbsTol=1e-5);
            testCase.verifyEqual(result.LowerBounds(:, end), min(expected, [], 2), AbsTol=1e-5);
            testCase.verifyEqual(result.UpperBounds(:, end), max(expected, [], 2), AbsTol=1e-5);

            function refitted = refit(mdv)
                refitted = testCase.fit(testCase.effluxObjective(mdv), refitOptions);
            end
        end

        function fisherRadiusHandlesCornersAndNullModes(testCase)
            geometry = openmebius.mfa.BraceLocalGeometry(zeros(0,2));
            H = geometry.fisherFactor([2 0;0 1],0.001);
            options = optimoptions('lsqlin',Display='off');
            [d,ok,~,len] = geometry.trustStep(H,[-4;-3],[1 0],0.1,1,options);
            testCase.verifyTrue(ok);
            testCase.verifyLessThanOrEqual(len,1+1e-10);
            testCase.verifyGreaterThan(len,0.99);
            testCase.verifyEqual(d(1),0.1,AbsTol=1e-5);
            testCase.verifyEqual(norm([2*d(1);d(2)]),len,AbsTol=1e-10);
            [H,nullity] = geometry.fisherFactor([2 1;4 2]);
            testCase.verifyEqual(nullity,1);
            testCase.verifyEqual(rank(H),2);
            [radius,accepted] = geometry.updateRadius(2,-1,10,2);
            testCase.verifyFalse(accepted);
            testCase.verifyEqual(radius,0.5);
            [radius,accepted] = geometry.updateRadius(2,9,10,2);
            testCase.verifyTrue(accepted);
            testCase.verifyEqual(radius,4);
        end

        function outwardArithmeticAndCoupledBlock(testCase)
            import openmebius.mfa.BraceInterval
            smallest = eps(0);
            testCase.verifyLessThan(BraceInterval.down(0),0);
            testCase.verifyGreaterThan(BraceInterval.up(0),0);
            tiny = BraceInterval(smallest).*BraceInterval(0.25);
            testCase.verifyGreaterThanOrEqual(tiny.U,smallest);
            testCase.verifyEqual(BraceInterval.down(inf),realmax);
            q = BraceInterval(1)./BraceInterval(-1,1);
            testCase.verifyEqual([q.L q.U],[-inf inf]);
            A = [2 -1;-1 2];
            [x,ok] = BraceInterval(A-0.01,A+0.01).solve(BraceInterval(eye(2)));
            testCase.verifyTrue(ok);
            for k = 0:15
                trial = A + reshape(0.01*(2*double(bitget(k,1:4))-1),2,2);
                testCase.verifyLessThanOrEqual(x.L,trial\eye(2));
                testCase.verifyGreaterThanOrEqual(x.U,trial\eye(2));
            end
            [~,ok] = BraceInterval([1 -1;-1 1]).solve(BraceInterval(eye(2)));
            testCase.verifyFalse(ok);
        end

        function independentProofChecksFeasibilityAndGap(testCase)
            import openmebius.mfa.BraceCertificate
            obj = testCase.objective();
            fit = testCase.fit(obj,openmebius.mfa.SteadyStateOptions(Algorithm="brace", ...
                BraceAbsoluteGap=0.01,BraceRelativeGap=0,BraceVerificationNodes=511));
            record = fit.Output.certificate;
            testCase.verifyTrue(record.witnessVerified && record.verified);
            testCase.verifyLessThanOrEqual(record.lowerBound,14/3);
            testCase.verifyGreaterThanOrEqual(record.upperBound,14/3);
            testCase.verifyLessThanOrEqual(record.gap,0.01);
            testCase.verifyEqual(fit.ExitFlag,1);
            h = fit.Output.local.trustHistory;
            testCase.verifyLessThanOrEqual(h(:,2),h(:,1)+1e-9);
            limited = testCase.fit(obj,openmebius.mfa.SteadyStateOptions( ...
                Algorithm="brace",BraceVerificationNodes=1));
            testCase.verifyEqual(limited.ExitFlag,0);
            testCase.verifyEqual(limited.Output.certificate.status,"node limit");
            bad = BraceCertificate.verify(obj,1.01);
            testCase.verifyFalse(bad.witnessVerified || bad.verified);
            testCase.verifyEqual(bad.upperBound,inf);
            bad = BraceCertificate.verify(obj,0.4,LinearEqualityMatrix=1,LinearEqualityRightHandSide=0.3);
            testCase.verifyFalse(bad.witnessVerified);
            bad = BraceCertificate.verify(testCase.objective(helpers.BraceNetworkModel(Singular=true)),0.5);
            testCase.verifyFalse(bad.witnessVerified);
            canceled = BraceCertificate.verify(obj,0.4,CancellationRequested=@() true);
            testCase.verifyEqual(canceled.status,"canceled");
        end

        function verifiedConvolutionBoundsContainOptimum(testCase)
            obj = testCase.objective(helpers.BraceNetworkModel(Convolution=true));
            [x,y] = fminbnd(@(z)obj.evaluate(z),0,1,optimset('TolX',1e-12));
            c = openmebius.mfa.BraceCertificate.verify(obj,x,MaxNodes=65);
            testCase.verifyLessThanOrEqual(c.lowerBound,y);
            testCase.verifyGreaterThan(c.lowerBound,0);
            testCase.verifyGreaterThanOrEqual(c.upperBound,y);
            testCase.verifyLessThanOrEqual(c.pointRSS(1),y);
            testCase.verifyEqual(c.pointRSS(2),y,AbsTol=1e-10);
        end

        function profileEndpointsRespectNetAndConstantRates(testCase)
            obj = testCase.objective();
            z = 1.1/3;
            C = [1 0;1 -1;1 1];
            [r,info] = openmebius.mfa.BraceFluxProfile.interval(obj,[z;1-z],C,DeltaRSS=3);
            testCase.verifyTrue(info.converged && ~info.referenceImproved);
            testCase.verifyEqual(r.Lower,C*[z;1-z]-[0.1;0.2;0],AbsTol=1e-5);
            testCase.verifyEqual(r.Upper,C*[z;1-z]+[0.1;0.2;0],AbsTol=1e-5);
            for k = 1:3
                for side = 1:2
                    v = info.witnessFlux(:,k,side);
                    testCase.verifyEqual(C(k,:)*v,info.inner(k,side),AbsTol=1e-9);
                    testCase.verifyLessThanOrEqual(obj.evaluateFlux(v),info.rssCutoff);
                end
            end
        end

        function nonlinearProfilesBracketCrossingsAndReportLimits(testCase)
            obj = testCase.objective(helpers.BraceNetworkModel(Convolution=true));
            [z,best] = fminbnd(@(x)obj.evaluate(x),0,1,optimset('TolX',1e-12));
            [r,info] = openmebius.mfa.BraceFluxProfile.interval(obj,[z;1-z],[1 0],Tolerance=1e-4);
            testCase.verifyTrue(info.converged);
            testCase.verifyGreaterThan(info.tailSolves,0);
            testCase.verifyEqual(info.rssCutoff,best+3.841458820694,AbsTol=1e-9);
            f = @(x)obj.evaluate(x)-info.rssCutoff;
            lo = fzero(f,[0 z]);
            hi = fzero(f,[z 1]);
            testCase.verifyLessThanOrEqual(r.OuterLower,lo+1e-8);
            testCase.verifyGreaterThanOrEqual(r.OuterUpper,hi-1e-8);
            testCase.verifyEqual([r.Lower r.Upper],[lo hi],AbsTol=1e-4);
            [r,info] = openmebius.mfa.BraceFluxProfile.interval(obj,[z;1-z],[1 0],MaxSteps=1);
            testCase.verifyFalse(info.converged);
            testCase.verifyTrue(isnan(r.Lower) && isnan(r.Upper));
            [~,info] = openmebius.mfa.BraceFluxProfile.interval(obj,[z;1-z],[1 0], ...
                CancellationRequested=@() true);
            testCase.verifyTrue(info.canceled);
        end

        function profileContainsKnownLinearAndNetExtrema(testCase)
            obj = testCase.objective();
            center = 1.1 / 3;
            reference = [center; 1-center];
            % F(z) = F(center) + 300*(z-center)^2.
            C = [1 0; 1 -1; 1 1];
            [ranges, info] = openmebius.mfa.BraceFluxProfile.enclose(obj, reference, 3, C);
            testCase.verifyEqual(ranges.Reference, C*reference, AbsTol = 1e-12);
            testCase.verifyGreaterThan(info.auxiliaryLPs, 0);
            testCase.verifyEqual(info.localNullity, 0);
            halfWidth = [0.1;0.2;0];
            testCase.verifyLessThanOrEqual(ranges.OuterLower, C*reference - halfWidth + 1e-8);
            testCase.verifyGreaterThanOrEqual(ranges.OuterUpper, C*reference + halfWidth - 1e-8);
            testCase.verifyLessThan(ranges.OuterUpper - ranges.OuterLower, 2*halfWidth + 1e-3);
            testCase.verifyError(@() openmebius.mfa.BraceFluxProfile.enclose( ...
                obj, [1;1], 3, C), "OpenMebius2:BRACE:InvalidReference");
        end

        function oneParentIsCopiedOnlyForConservativeRows(testCase)
            model = helpers.BraceNetworkModel();
            p = model.Snapshot.toStruct();
            p.globalAn = -2;
            p.globalBn = [-2 0];
            p.globalBnList = zeros(0, 5);
            model.Snapshot = openmebius.domain.model.EMUNetworkSnapshot(p);
            obj = testCase.objective(model);
            domain = openmebius.mfa.BraceFluxDomain(obj.Problem, obj.RightHandSide, 1e-8);
            rel = openmebius.mfa.BraceEMURelaxation(obj, domain);
            testCase.verifyEqual(rel.TransferRows, 2);
            testCase.verifyEqual(rel.Lower(rel.StateIndices{1}(:)), [1; 0]);
            p.globalAn = -3;
            model.Snapshot = openmebius.domain.model.EMUNetworkSnapshot(p);
            rel = openmebius.mfa.BraceEMURelaxation(testCase.objective(model), domain);
            testCase.verifyEqual(rel.TransferRows, 0);
            testCase.verifyEqual(rel.NormalizedStates, 0);
        end

        function productSlackPreservesKnownMeasuredSquareMinimum(testCase)
            model = helpers.BraceNetworkModel(Convolution = true);
            p = model.Snapshot.toStruct();
            p.globalMDVList = [1 0 1 1 1; 1 0 1 3 2; 1 1 1 3 2];
            p.globalMDVSize = 5;
            model.Snapshot = openmebius.domain.model.EMUNetworkSnapshot(p);
            problem = testCase.problem([1;1]);
            obj = openmebius.mfa.SteadyStateObjective(Problem = problem, ...
                RightHandSide = problem.RightHandSide, Model = model, ...
                SubstrateEMUs = {eye(2)}, ExperimentalMDV = [0.3;0.7;0.4;0.2;0.4], ...
                MeasurementStandardDeviation = 0.1, FragmentMask = true(5, 1));
            domain = openmebius.mfa.BraceFluxDomain(problem, problem.RightHandSide, 1e-8);
            m = openmebius.mfa.BraceEMURelaxation(obj, domain);
            [lo, hi] = m.initialBox(inf);
            [lo, hi] = m.propagate(lo, hi, 10);
            convex = openmebius.mfa.BraceConvexBounds(m, lo, hi);
            [base, ~, ~, ~, gain] = convex.lowerBound();
            testCase.verifyGreaterThan(gain, 0);
            [~, minimum] = fminbnd(@(z) obj.evaluate(z), 0, 1, optimset('TolX', 1e-12));
            testCase.verifyLessThanOrEqual(base + gain, minimum + 1e-9);
            % Now ask for w=0 at x=0.3. The midpoint tangent is tight
            % there but a tangent at the relaxed optimum must separate it.
            other = openmebius.mfa.SteadyStateObjective(Problem=problem, ...
                RightHandSide=problem.RightHandSide,Model=model,SubstrateEMUs={eye(2)}, ...
                ExperimentalMDV=[0.3;0.7;0;0.6;0.4],MeasurementStandardDeviation=0.1, ...
                FragmentMask=true(5,1));
            m = openmebius.mfa.BraceEMURelaxation(other,domain);
            [lo,hi] = m.initialBox(inf);
            [lo,hi] = m.propagate(lo,hi,10);
            convex = openmebius.mfa.BraceConvexBounds(m,lo,hi);
            base = convex.lowerBound();
            [separated,~,~,~,~,cuts] = convex.lowerBound(3);
            [~,minimum] = fminbnd(@(z)other.evaluate(z),0,1,optimset('TolX',1e-12));
            testCase.verifyGreaterThan(cuts,0);
            testCase.verifyGreaterThan(separated,base);
            testCase.verifyLessThanOrEqual(separated,minimum+1e-9);
        end

        function curvatureDifferentiatesTurnover(testCase)
            model = helpers.BraceNetworkModel(Convolution = true);
            p = model.Snapshot.toStruct();
            p.globalAnList(1, 5) = 2;
            p.globalBnList(1, 5) = 2;
            model.Snapshot = openmebius.domain.model.EMUNetworkSnapshot(p);
            obj = testCase.objective(model);
            s = openmebius.mfa.BraceEMUSensitivity(obj, [1;-1]);
            f = [0.3;0.7];
            [~, ~, second] = s.evaluate(obj, f, 1);
            df = 1e-5 * [1;-1];
            finiteDifference = (s.evaluate(obj, f+df) - s.evaluate(obj, f-df)) / 2e-5;
            testCase.verifyEqual(second, finiteDifference, AbsTol = 1e-6);
        end

        function directionalCurvatureIncludesConvolutionAndNetRate(testCase)
            obj = testCase.objective(helpers.BraceNetworkModel(Convolution = true));
            map = [1; -1];
            f = [0.34; 0.66];
            s = openmebius.mfa.BraceEMUSensitivity(obj, map);
            [tangent, residual, second] = s.evaluate(obj, f, -0.3);
            J = s.evaluate(obj, f);
            testCase.verifyEqual(tangent, J * (-0.3), AbsTol = 1e-12);
            testCase.verifyEqual(residual, obj.residuals(f), AbsTol = 1e-12);
            testCase.verifyEqual(second, [1.8; 1.8; 1.8; 1.8; 0], AbsTol = 1e-12);
        end

        function schurStepAndActiveFaceRespectConstraints(testCase)
            geometry = openmebius.mfa.BraceLocalGeometry([2 1; 4 2]);
            H = [1 0; 2 1; 0 1; 0.2 0; 0 0.2];
            b = [1; 1; 0; 0; 0];
            options = optimoptions('lsqlin', Display = 'off');
            [d, ok, used] = geometry.step(H, b, eye(2), [1;1], options);
            testCase.verifyTrue(ok && used);
            testCase.verifyEqual(d, H \ b, AbsTol = 1e-10);
            [d, ok, used] = geometry.step(H, b, eye(2), [0.15;1], options);
            testCase.verifyTrue(ok && ~used);
            testCase.verifyEqual(d(1), 0.15, AbsTol = 1e-6);
            correction = geometry.acceleration(H, [0.1;0.1;0.1], ...
                d, eye(2), [0.15;1], 1e-6);
            testCase.verifyEqual(correction(1), 0, AbsTol = 1e-12);
            testCase.verifyGreaterThan(abs(correction(2)), 0);
            testCase.verifyLessThanOrEqual(d + correction, [0.15;1] + 1e-7);
        end

        function conservationRequiresCompleteNormalizedInputs(testCase)
            obj = testCase.objective(helpers.BraceNetworkModel(Convolution = true));
            domain = openmebius.mfa.BraceFluxDomain(obj.Problem, obj.RightHandSide, 1e-8);
            model = openmebius.mfa.BraceEMURelaxation(obj, domain);
            testCase.verifyEqual(model.NormalizedStates, 2);
            testCase.verifyEqual(model.ProductSums, 4);
            % The exact lifted state must satisfy every new identity.
            for z = [0; 0.17; 0.62; 1]'
                values = model.Lower;
                values(model.Flux) = [z; 1-z];
                values(model.Coordinates) = z;
                for e = 1:2
                    amounts = values(model.Flux)' * obj.SubstrateEMUs{e};
                    values(model.StateIndices{e}) = amounts;
                end
                p = model.Products;
                values(p(:, 3)) = values(p(:, 1)) .* values(p(:, 2));
                % Complete the unobserved intermediate convolution columns
                % by solving only the remaining linear balances.
                missing = model.Upper > model.Lower;
                missing([model.Flux; model.Coordinates; p(:, 3)]) = false;
                for e = 1:2
                    missing(model.StateIndices{e}) = false;
                end
                idx = find(missing);
                values(idx) = 0;
                values(idx) = model.Balance(:, idx) \ (model.RHS - model.Balance*values);
                testCase.verifyEqual(model.Balance*values, model.RHS, AbsTol = 1e-11);
                testCase.verifyEqual(model.FixedRSS + sum(model.Weight(idx).* ...
                    (values(idx)-model.Target(idx)).^2), obj.evaluate(z), AbsTol = 1e-9);
            end
            raw = openmebius.mfa.SteadyStateObjective(Problem = obj.Problem, ...
                RightHandSide = obj.RightHandSide, Model = obj.Model, ...
                SubstrateEMUs = {0.9 * eye(2)}, ExperimentalMDV = zeros(3, 1), ...
                FragmentMask = true(3, 1));
            unscaled = openmebius.mfa.BraceEMURelaxation(raw, domain);
            testCase.verifyEqual(unscaled.NormalizedStates, 0);
            testCase.verifyEqual(unscaled.ProductSums, 0);
        end

        function boundsContainKnownMinimumFromDifferentStarts(testCase)
            % Ignoring the masked row, the three targets for x are
            % 0.2, 0.4 and 0.5.
            obj = testCase.objective();
            optimum = (0.2 + 0.4 + 0.5) / 3;
            exact = obj.evaluate(optimum);
            for seed = [-8, 0.92, NaN]
                settings = openmebius.mfa.SteadyStateOptions(Algorithm = "brace", ...
                    BraceMaxNodes = 511, BraceAbsoluteGap = 0.01, BraceRelativeGap = 0);
                fit = testCase.fit(obj, settings, InitialIndependentValues = seed);
                out = fit.Output;
                testCase.verifyEqual(fit.ExitFlag, 1);
                testCase.verifyEqual(out.nodes, 1);
                testCase.verifyLessThanOrEqual(out.pointRSS(1), fit.ObjectiveValue);
                testCase.verifyGreaterThanOrEqual(out.pointRSS(2), fit.ObjectiveValue);
                testCase.verifyLessThanOrEqual(out.pointRSS(2) - out.lowerBound, out.gapTolerance);
                testCase.verifyGreaterThan(out.relaxation.firstQP, ...
                    out.relaxation.intervalBound);
                testCase.verifyEqual(fit.IndependentValues, optimum, AbsTol = 1e-5);
                testCase.verifyEqual(fit.ObjectiveValue, obj.evaluate(fit.IndependentValues), AbsTol = 1e-12);
                testCase.verifyLessThanOrEqual(out.gap, out.gapTolerance);
                testCase.verifyGreaterThan(out.lowerBound, 0);
                testCase.verifyLessThanOrEqual(out.lowerBound, exact + 1e-10);
                testCase.verifyGreaterThanOrEqual(out.upperBound, exact - 1e-10);
                testCase.verifyTrue(all(diff(out.braceTrace(:, 4)) <= 0));
                testCase.verifyTrue(all(diff(out.braceTrace(:, 5)) >= -1e-12));
                testCase.verifyEqual(out.braceTrace(end, 9), 1);
            end
        end

        function analyticSensitivityMatchesMaskedResiduals(testCase)
            for convolve = [false, true]
                obj = testCase.objective(helpers.BraceNetworkModel(Convolution = convolve));
                domain = openmebius.mfa.BraceFluxDomain(obj.Problem, obj.RightHandSide, 1e-8);
                derivative = openmebius.mfa.BraceEMUSensitivity(obj, domain.Map);
                for z = [0.23, 0.6]
                    f = domain.Offset + domain.Map * z;
                    [J, r] = derivative.evaluate(obj, f);
                    step = 1e-5;
                    df = domain.Map * step;
                    numerical = (obj.residuals(f + df) - obj.residuals(f - df)) / (2 * step);
                    testCase.verifyEqual(r, obj.residuals(f), AbsTol = 1e-12);
                    testCase.verifyEqual(J, numerical, AbsTol = 1e-8);
                end
            end
        end

        function experimentSpecificMaskIsUsedConsistently(testCase)
            base = testCase.objective(helpers.BraceNetworkModel(Convolution = true));
            mask = logical([1 0; 0 0; 1 1]);
            y = base.ExperimentalMDV;
            y(~mask) = NaN;
            obj = openmebius.mfa.SteadyStateObjective(Problem = base.Problem, ...
                RightHandSide = base.RightHandSide, Model = base.Model, ...
                SubstrateEMUs = base.SubstrateEMUs, ExperimentalMDV = y, FragmentMask = mask, ...
                EffluxPenalty = base.EffluxPenalty, MeasurementStandardDeviation = 0.1);
            domain = openmebius.mfa.BraceFluxDomain(obj.Problem, obj.RightHandSide, 1e-8);
            f = domain.Offset + domain.Map * 0.6;
            step = domain.Map * 1e-5;
            [J, r] = openmebius.mfa.BraceEMUSensitivity(obj, domain.Map).evaluate(obj, f);
            testCase.verifyEqual(r, obj.residuals(f), AbsTol = 1e-12);
            testCase.verifyEqual(J, (obj.residuals(f + step) - obj.residuals(f - step)) / 2e-5, AbsTol = 1e-8);
            [lower, ~, upper] = openmebius.mfa.BraceEMUBounds(obj).lowerBound(f, zeros(size(f)));
            testCase.verifyEqual([lower upper], obj.evaluate(0.6) * [1 1], RelTol = 1e-8);
            [~, reference] = fminbnd(@(z) obj.evaluate(z), 0, 1, optimset('TolX', 1e-12));
            fit = testCase.fit(obj, openmebius.mfa.SteadyStateOptions(Algorithm = "brace"));
            testCase.verifyEqual(fit.ObjectiveValue, reference, AbsTol = 1e-6);
            testCase.verifyLessThanOrEqual(fit.Output.lowerBound, reference + 1e-9);
        end

        function replicateFloorIgnoresUnselectedExperiments(testCase)
            model = helpers.BraceNetworkModel();
            network = model.Snapshot.toStruct();
            network.globalMDVList(2, :) = [1 0 1 3 1];
            network.globalMDVSize = 4;
            model.Snapshot = openmebius.domain.model.EMUNetworkSnapshot(network);
            p = testCase.problem([1; 1]);
            obj = openmebius.mfa.SteadyStateObjective(Problem = p, ...
                RightHandSide = p.RightHandSide, Model = model, ...
                SubstrateEMUs = {eye(2), fliplr(eye(2))}, ...
                ExperimentalMDV = [0.2 0.6; 0 0; 0.4 NaN; 0 0], ...
                FragmentMask = logical([1 1; 0 0; 1 0; 0 0]), MeasurementStandardDeviation = 0.1);
            lower = openmebius.mfa.BraceEMUBounds(obj).lowerBound([0.5; 0.5], [0.5; 0.5]);
            testCase.verifyEqual(lower, 2, AbsTol = 1e-8);
            proof = openmebius.mfa.BraceCertificate.verify(obj, 0.3, MaxNodes = 1);
            testCase.verifyGreaterThanOrEqual(proof.lowerBound, 2 - 1e-8);
            testCase.verifyLessThanOrEqual(proof.lowerBound, obj.evaluate(0.3));
        end

        function relaxationRetainsImprovingPointsInSubdomains(testCase)
            obj = testCase.objective(helpers.BraceNetworkModel(Convolution = true));
            domain = openmebius.mfa.BraceFluxDomain(obj.Problem, obj.RightHandSide, 1e-8);
            bounds = openmebius.mfa.BraceEMUBounds(obj);
            model = openmebius.mfa.BraceEMURelaxation(obj, domain);
            cutoff = obj.evaluate(0.65);
            [f, df] = domain.fluxBox(domain.Lower, domain.Upper);
            [~, states] = bounds.lowerBound(f, df);
            [lo, hi] = model.initialBox(cutoff, states);
            [root, ~, lo, hi, stats] = model.bound(lo, hi, cutoff, true, @() false);
            testCase.verifyGreaterThan(stats(3), 0);
            for left = 0.2:0.1:0.7
                right = left + 0.1;
                [f, df] = domain.fluxBox(left, right);
                [~, states] = bounds.lowerBound(f, df);
                [a, b] = model.initialBox(cutoff, states);
                a(model.Coordinates) = left;
                b(model.Coordinates) = right;
                estimate = model.bound(max(a, lo), min(b, hi), cutoff, false, @() false);
                for z = linspace(left, right, 11)
                    rss = obj.evaluate(z);
                    testCase.verifyLessThanOrEqual(max(root, estimate), min(cutoff, rss) + 1e-8);
                    if rss <= cutoff
                        flux = domain.Offset + domain.Map * z;
                        for e = 1:numel(obj.SubstrateEMUs)
                            [~, x] = openmebius.mfa.EMUMDVCalculator().calculate( ...
                                obj.Model.getEMUNetworkSnapshot(), flux, obj.SubstrateEMUs{e});
                            ids = model.StateIndices{e};
                            testCase.verifyTrue(all(lo(ids(:)) <= x(:) + 1e-9));
                            testCase.verifyTrue(all(hi(ids(:)) >= x(:) - 1e-9));
                        end
                    end
                end
            end
        end

        function nonlinearSearchClosesGapAroundIndependentMinimum(testCase)
            obj = testCase.objective(helpers.BraceNetworkModel(Convolution = true));
            % The two equal-flux sums are fixed, so the forward model
            % reduces to two squared proportions and a net efflux.
            rss = @(z) 100 * ((z^2 - .2)^2 + (z^2 - .35)^2 + ...
                ((1-z)^2 - .1)^2 + ((1-z)^2 - .6)^2) + 25 * (2*z - 1)^2;
            [~, reference] = fminbnd(rss, 0, 1, optimset('TolX', 1e-12));
            settings = openmebius.mfa.SteadyStateOptions(Algorithm = "brace");
            fit = testCase.fit(obj, settings);
            testCase.verifyEqual(fit.ExitFlag, 1);
            testCase.verifyGreaterThan(fit.Output.nodes, 1);
            testCase.verifyLessThanOrEqual(fit.Output.lowerBound, reference + 1e-9);
            testCase.verifyEqual(fit.ObjectiveValue, reference, AbsTol = 1e-6);
            testCase.verifyLessThanOrEqual(fit.Output.gap, fit.Output.gapTolerance);
        end

        function cappedSearchKeepsFeasibleSolutionAndOpenGap(testCase)
            settings = openmebius.mfa.SteadyStateOptions(Algorithm = "brace", BraceMaxNodes = 1);
            nonlinear = testCase.objective(helpers.BraceNetworkModel(Convolution = true));
            fit = testCase.fit(nonlinear, settings);
            testCase.verifyEqual(fit.ExitFlag, 0);
            testCase.verifyEqual(fit.Output.status, "node limit");
            testCase.verifyGreaterThan(fit.Output.gap, fit.Output.gapTolerance);
            testCase.verifyLessThanOrEqual(fit.Output.constrviolation, settings.ConstraintTolerance);
            testCase.verifyEqual(sum(fit.Flux), 1, AbsTol = 1e-12);
            fit = testCase.fit(testCase.objective(), settings, CancellationRequested = @() true);
            testCase.verifyEqual(fit.Output.status, "canceled");
            settings = openmebius.mfa.SteadyStateOptions(Algorithm = "brace", MaxFunctionEvaluations = 1);
            fit = testCase.fit(testCase.objective(), settings);
            testCase.verifyEqual(fit.Output.status, "evaluation limit");
            testCase.verifyEqual(fit.Output.funcCount, 1);
        end

        function rankedStartsAreRepeatableAndOptional(testCase)
            % An open gap after the root starts ranked local searches. A
            % private stream keeps them independent of the global state.
            obj = testCase.objective(helpers.BraceNetworkModel(Convolution = true));
            settings = openmebius.mfa.SteadyStateOptions(Algorithm = "brace", BraceMaxNodes = 1);
            rng(1);
            first = testCase.fit(obj, settings);
            rng(2);
            second = testCase.fit(obj, settings);
            testCase.verifyGreaterThan(first.Output.local.rankedStarts, 0);
            testCase.verifyGreaterThan(first.Output.local.refinedStarts, 0);
            testCase.verifyLessThanOrEqual(first.Output.local.refinedStarts, settings.BraceLocalStarts);
            testCase.verifyEqual(second.ObjectiveValue, first.ObjectiveValue);
            testCase.verifyEqual(second.Flux, first.Flux);
            settings = openmebius.mfa.SteadyStateOptions(Algorithm = "brace", BraceMaxNodes = 1, ...
                BraceLocalStarts = 0);
            single = testCase.fit(obj, settings);
            testCase.verifyEqual(single.Output.local.rankedStarts, 0);
            testCase.verifyEqual(single.Output.local.refinedStarts, 0);
            testCase.verifyLessThanOrEqual(first.ObjectiveValue, single.ObjectiveValue);
        end

        function fixedCoordinateAndSingularBlockAreDistinct(testCase)
            settings = openmebius.mfa.SteadyStateOptions(Algorithm = "brace");
            fit = testCase.fit(testCase.objective(), settings, ...
                LinearEqualityMatrix = 1, LinearEqualityRightHandSide = 0.3);
            testCase.verifyEqual(fit.Flux, [0.3; 0.7], AbsTol = 1e-10);
            testCase.verifyEqual(fit.ExitFlag, 1);
            singular = testCase.objective(helpers.BraceNetworkModel(Singular = true));
            testCase.verifyError(@() testCase.fit(singular, settings, ...
                LinearEqualityMatrix = 1, LinearEqualityRightHandSide = 0.3), ...
                "OpenMebius2:BRACE:NoRegularFit");
        end

        function intervalEnclosesConvolutionsAndMultipleExperiments(testCase)
            obj = testCase.objective(helpers.BraceNetworkModel(Convolution = true));
            b = openmebius.mfa.BraceEMUBounds(obj);
            for mid = [0.12 0.36 0.85]
                lower = b.lowerBound([mid; 1 - mid], [0.06; 0.06]);
                for x = mid + linspace(-0.06, 0.06, 17)
                    testCase.verifyLessThanOrEqual(lower, obj.evaluate(x) + 1e-9);
                end
            end
            testCase.verifyGreaterThan(lower, 0);
        end

        function rejectsUnboundedFluxes(testCase)
            p = testCase.problem([1; inf]);
            testCase.verifyError(@() openmebius.mfa.BraceFluxDomain(p, [1; 0], 1e-8), ...
                "OpenMebius2:BRACE:Unbounded");
        end

        function identicalFragmentsShareOnePredictionPerExperiment(testCase)
            model = helpers.BraceNetworkModel();
            network = model.Snapshot.toStruct();
            network.globalMDVList(2, :) = [1 0 1 3 1];
            network.globalMDVSize = 4;
            model.Snapshot = openmebius.domain.model.EMUNetworkSnapshot(network);
            p = testCase.problem([1; 1]);
            obj = openmebius.mfa.SteadyStateObjective(Problem = p, ...
                RightHandSide = p.RightHandSide, Model = model, ...
                SubstrateEMUs = {eye(2), fliplr(eye(2))}, ...
                ExperimentalMDV = [0.2 0.6; 0 0; 0.4 0.8; 0 0], ...
                FragmentMask = logical([1; 0; 1; 0]), MeasurementStandardDeviation = 0.1);
            b = openmebius.mfa.BraceEMUBounds(obj);
            % Each experiment has two observations, each one SD away
            % from that experiment's mean. Their irreducible RSS is four.
            lower = b.lowerBound([0.5; 0.5], [0.5; 0.5]);
            testCase.verifyEqual(lower, 4, AbsTol = 1e-8);
            testCase.verifyLessThanOrEqual(lower, obj.evaluate(0.3));
            proof = openmebius.mfa.BraceCertificate.verify(obj,0.3,MaxNodes=1);
            testCase.verifyEqual(proof.lowerBound,4,AbsTol=1e-10);
        end

        function reversibleFVAStoresNetBoundsNotSignedRates(testCase)
            p = openmebius.mfa.MFAProblem(Stoichiometry = eye(2), ...
                RightHandSide = [2; 0], LowerBounds = [1; -2], UpperBounds = [2; -1], ...
                IndependentMask = [true; true], BoundaryReactionMask = [true; true]);
            q = openmebius.mfa.BraceFluxDomain.directionalProblem(p, [1 2], [-8 10]);
            testCase.verifyEqual(q.LowerBounds, [2; 0]);
            testCase.verifyEqual(q.UpperBounds, [10; 8]);
            d = openmebius.mfa.BraceFluxDomain(q, q.RightHandSide, 1e-8);
            testCase.verifyTrue(all(d.A * [7; 4] <= d.B));
            testCase.verifyFalse(all(d.A * [7; 1] <= d.B));
            testCase.verifyFalse(all(d.A * [2; -1] <= d.B));
        end

        function reachedFluxBoundsAreReportedForTheBaseFit(testCase)
            % The RSS is 100*d^2 + 80*d + 32 for a labeling difference
            % d = 1/(1+2e), so the fit uses the largest exchange rate e.
            obj = testCase.exchangeObjective([0.5 0.9], [-10 10]);
            d = 1/21;
            settings = openmebius.mfa.SteadyStateOptions(Algorithm = "brace", ...
                BraceFluxLimits = [-10 10]);
            log = strings(0, 2);
            fit = testCase.fit(obj, settings, MessageReporter = @record);
            testCase.assertEqual(fit.Flux, [10; 10], AbsTol = 1e-5);
            testCase.verifyEqual(fit.ObjectiveValue, 100*d^2 + 80*d + 32, RelTol = 1e-5);
            testCase.verifyEqual(fit.Output.fluxLimits.reactions, "r1");
            % The slope along e is -2*d^2*(200*d + 80). The bound is 10.
            testCase.verifyEqual(fit.Output.fluxLimits.effect, ...
                20*d^2*(200*d + 80), RelTol = 1e-5);
            testCase.verifyEqual(log(log(:, 1) == "warning", 2), ...
                "BRACE reached the FVA flux bounds [-10, 10] at r1. " + ...
                "Wider bounds may lower the RSS by up to about 4.06. " + ...
                "Widen both bounds and refit.");

            % Refits for confidence intervals and canceled fits stay silent.
            log = strings(0, 2);
            refit = testCase.fit(obj, settings.withoutBraceVerification(), ...
                MessageReporter = @record);
            testCase.verifyEqual(refit.Flux, fit.Flux);
            testCase.verifyFalse(isfield(refit.Output, "fluxLimits"));
            canceled = testCase.fit(obj, settings, MessageReporter = @record, ...
                CancellationRequested = @() true);
            testCase.verifyFalse(isfield(canceled.Output, "fluxLimits"));
            testCase.verifyFalse(any(contains(log(:, 2), "FVA flux bounds")));

            function record(level, message)
                log(end + 1, :) = [level, message];
            end
        end

        function fitInsideTheFluxBoundsIsNotReported(testCase)
            % The pools differ by 0.2 at an exchange rate of 2.
            obj = testCase.exchangeObjective([0.6 0.4], [-10 10]);
            settings = openmebius.mfa.SteadyStateOptions(Algorithm = "brace", ...
                BraceFluxLimits = [-10 10]);
            log = strings(0, 1);
            fit = testCase.fit(obj, settings, MessageReporter = @record);
            testCase.assertEqual(fit.Flux, [2; 2], AbsTol = 0.1);
            testCase.verifyEmpty(fit.Output.fluxLimits.reactions);
            testCase.verifyFalse(any(contains(log, "FVA flux bounds")));

            function record(~, message)
                log(end + 1) = message;
            end
        end

        function fluxBoundReportSeparatesHarmlessContacts(testCase)
            check = @openmebius.mfa.BraceFluxLimits.report;
            obj = testCase.exchangeObjective([0.5 0.5], [-10 10]);
            level = "";
            text = "";
            reached = check(obj, [1; 1], [10; 10], [-10 10], 0.44, @record);
            testCase.verifyEqual(reached.reactions, "r1");
            testCase.verifyEqual(level, "info");
            testCase.verifyEqual(text, "BRACE reached the FVA flux bounds [-10, 10] at r1. " + ...
                "The effect on the RSS is below the gap tolerance.");
            % A zero lower bound excludes a reverse rate the data ask for.
            % The slope is -400, but the RSS of 100 limits the decrease.
            check(obj, [1; 1], [0; 0], [0 10], 0.01, @record);
            testCase.verifyEqual(level, "warning");
            testCase.verifySubstring(text, "[0, 10] at r1. " + ...
                "Wider bounds may lower the RSS by up to about 100. ");
            % It has no effect once labeling argues against any exchange.
            reached = check(testCase.exchangeObjective([1 0], [-10 10]), ...
                [1; 1], [0; 0], [0 10], 0.01, @fail);
            testCase.verifyEmpty(reached.reactions);
            % A bound on a net rate always counts. Its effect is unknown.
            obj = testCase.effluxObjective();
            reached = check(obj, eye(2), [0.35; 1], [-1 1], 0.01, @record);
            testCase.verifyEqual(reached, struct("reactions", "flux 2", "effect", NaN));
            testCase.verifyEqual(level, "warning");
            testCase.verifyEqual(text, "BRACE reached the FVA flux bounds [-1, 1] at flux 2. " + ...
                "Widen both bounds and refit.");
            % It does not matter for a rate fixed by the measurements.
            reached = check(obj, [1; 0], [0.35; 1], [-1 1], 0.01, @fail);
            testCase.verifyEmpty(reached.reactions);

            function record(newLevel, newText)
                level = newLevel;
                text = newText;
            end

            function fail(~, message)
                testCase.verifyFail(message);
            end
        end

        function directionalConversionSupportsIrreversibleModels(testCase)
            p = testCase.problem([1; 1]);
            q = openmebius.mfa.BraceFluxDomain.directionalProblem(p, zeros(0, 2), [-8 10]);
            testCase.verifyEqual(q.LowerBounds, p.LowerBounds);
            testCase.verifyEqual(q.UpperBounds, p.UpperBounds);
        end
    end

    methods (Static)
        function p = problem(ub)
            p = openmebius.mfa.MFAProblem(Stoichiometry = [1 1; 1 0], ...
                RightHandSide = [1; 0.8], LowerBounds = [0; 0], UpperBounds = ub, ...
                IndependentMask = [false; true], BoundaryReactionMask = [true; false]);
        end

        function obj = objective(model)
            if nargin == 0
                model = helpers.BraceNetworkModel();
            end
            p = MFABraceSolverTest.problem([1; 1]);
            profile = openmebius.mfa.EffluxPerturbationProfile(ReactionIndices = 1, ...
                CounterReactionIndices = 2, ExperimentalValues = 0, StandardDeviations = 0.2);
            measurements = [0.2 0.6; NaN NaN];
            if model.Snapshot.GlobalMDVSize == 3
                measurements(3, :) = [0.1 0.35];
            end
            obj = openmebius.mfa.SteadyStateObjective(Problem = p, ...
                RightHandSide = p.RightHandSide, Model = model, ...
                SubstrateEMUs = {eye(2), fliplr(eye(2))}, ...
                ExperimentalMDV = measurements, FragmentMask = isfinite(measurements(:, 1)), ...
                EffluxPenalty = openmebius.mfa.EffluxPenalty(Profile = profile), ...
                MeasurementStandardDeviation = 0.1);
        end

        function obj = exchangeObjective(fraction, limits)
            % Data give the unlabeled fractions of pools X and Y. The net
            % rate of r1 is fixed at zero.
            p = openmebius.mfa.MFAProblem(Stoichiometry = [1 -1; 0 1], ...
                RightHandSide = [0; 1], LowerBounds = [0; 0], UpperBounds = [0; 0], ...
                IndependentMask = [false; true], BoundaryReactionMask = [false; true]);
            p = openmebius.mfa.BraceFluxDomain.directionalProblem(p, [1 2], limits);
            obj = openmebius.mfa.SteadyStateObjective(Problem = p, ...
                RightHandSide = p.RightHandSide, Model = helpers.ExchangeNetworkModel(), ...
                SubstrateEMUs = {eye(2)}, FragmentMask = true(4, 1), ...
                ExperimentalMDV = reshape([fraction; 1-fraction], [], 1), ...
                MeasurementStandardDeviation = 0.1);
        end

        function fit = fit(obj, settings, varargin)
            runner = openmebius.mfa.MFAIterationRunner();
            fit = runner.run(obj.Problem, obj.RightHandSide, obj, settings, varargin{:});
        end

        function obj = effluxObjective(mdv)
            % Two free rates, both MDV entries and their net efflux measured.
            if nargin == 0
                mdv = [0.35; 0.45];
            end
            p = openmebius.mfa.MFAProblem(Stoichiometry=eye(2),RightHandSide=[0.35;0.45], ...
                LowerBounds=[0;0],UpperBounds=[1;1],IndependentMask=true(2,1), ...
                BoundaryReactionMask=true(2,1));
            penalty = openmebius.mfa.EffluxPerturbationProfile(ReactionIndices=1, ...
                CounterReactionIndices=2,ExperimentalValues=-0.1,StandardDeviations=0.1);
            obj = openmebius.mfa.SteadyStateObjective(Problem=p,RightHandSide=p.RightHandSide, ...
                Model=helpers.BraceNetworkModel(),SubstrateEMUs={eye(2)}, ...
                ExperimentalMDV=mdv,FragmentMask=true(2,1),MeasurementStandardDeviation=0.1, ...
                EffluxPenalty=openmebius.mfa.EffluxPenalty(Profile=penalty));
        end
    end
end
