classdef EMUMDVCalculatorTest < matlab.unittest.TestCase

    methods (Test)

        function tinyTurnoverPreservesMassAndZeroIsUndefined(testCase)
            payload = EMUMDVCalculatorTest.createPayload();
            payload.globalAn = 0;
            payload.globalBn = 0;
            payload.globalAnList = [1 1 1 1 -1];
            payload.globalBnList = [1 1 1 1 -1];
            net = openmebius.domain.model.EMUNetworkSnapshot(payload);
            calc = openmebius.mfa.EMUMDVCalculator();
            for f = [1, 1e-8, 1e-16]
                vector = calc.calculate(net, f, [0.3 0.7]);
                testCase.verifyEqual(vector, [0.3; 0.7], AbsTol = 1e-14);
            end
            testCase.verifyTrue(all(isnan(calc.calculate(net, 0, [0.3 0.7]))));
        end

        function dmBlocksGroupCyclesInDependencyOrder(testCase)

            snapshot = EMUMDVCalculatorTest.createCascadeSnapshot();
            blocks = snapshot.DMBlocks{1};

            testCase.assertNumElements(blocks, 3);
            testCase.verifyEqual(blocks(1).Rows, 3);
            testCase.verifyEmpty(blocks(1).Upstream);
            testCase.verifyEqual(sort(blocks(2).Rows), [2, 4]);
            testCase.verifyEqual(blocks(2).Upstream, 3);
            testCase.verifyEqual(blocks(3).Rows, 1);
            testCase.verifyEqual(blocks(3).Upstream, 2);
            testCase.verifyEqual(snapshot.DMBlocks{2}.Rows, 1);

            restored = openmebius.domain.model.EMUNetworkSnapshot( ...
                snapshot.toStruct());
            testCase.verifyEqual(restored.DMBlocks, snapshot.DMBlocks);

        end

        function dmBlocksSeparateIndependentRowsAndSkipEmptySizes(testCase)

            payload = EMUMDVCalculatorTest.createConvolutionSnapshot().toStruct();
            payload.globalAn = zeros(2, 2, 2);
            snapshot = openmebius.domain.model.EMUNetworkSnapshot(payload);

            blocks = snapshot.DMBlocks{1};
            testCase.verifyNumElements(blocks, 2);
            testCase.verifyEqual(sort([blocks.Rows]), [1, 2]);
            testCase.verifyEmpty([blocks.Upstream]);
            testCase.verifyEmpty(snapshot.DMBlocks{2});

        end

        function blockSolveMatchesWholeSizeSolveAcrossFluxes(testCase)

            calculator = openmebius.mfa.EMUMDVCalculator();
            snapshot = EMUMDVCalculatorTest.createCascadeSnapshot();
            substrate = [0.25, 0.75, 0];

            % The reverse edge in the cycle can be inactive during fitting.
            for flux = [0, 1.5]
                [an, bn] = calculator.substituteAnBn(snapshot, flux);
                first = an(:, :, 1) \ ...
                    (bn(:, 1, 1) * substrate(1:2));
                input = conv(first(3, :), first(1, :));
                second = bn(1, 1, 2) * input / an(1, 1, 2);
                expected = [first(1, :), first(4, :), second].';

                actual = calculator.calculate(snapshot, flux, substrate);

                testCase.verifyEqual(actual, expected, AbsTol = 1e-12);
            end

        end

        function substituteXnYnUsesCallerSuppliedCouplings(testCase)

            snapshot = EMUMDVCalculatorTest.createCascadeSnapshot();
            calculator = openmebius.mfa.EMUMDVCalculator();
            [an, bn] = calculator.substituteAnBn(snapshot, 1);
            an(3, 1, 1) = 0.25;
            an(3, 3, 1) = -1.25;
            substrate = [0.25, 0.75, 0];
            expected = an(:, :, 1) \ ...
                (bn(:, 1, 1) * substrate(1:2));

            [xn, yn] = calculator.substituteXnYn(snapshot, substrate, an, bn);

            testCase.verifyEqual(xn(:, 1:2, 1), expected, AbsTol = 1e-12);
            testCase.verifyEqual(yn(1, :, 2), ...
                conv(expected(3, :), expected(1, :)), AbsTol = 1e-12);

        end

        function blockIntegrationMatchesCoupledTimeCourse(testCase)

            calculator = openmebius.mfa.EMUMDVCalculator();
            snapshot = EMUMDVCalculatorTest.createCascadeSnapshot();
            substrate = [0.25, 0.75, 0];
            pools = [2; 0.5; 1; 3];
            times = [0; 0.1; 0.8; 3; 10];
            rhs = @(~, x) calculator.calculateDerivative( ...
                snapshot, x, 1.5, substrate, pools);
            [~, history] = ode15s(rhs, times, snapshot.GlobalXn(:), ...
                odeset("RelTol", 1e-9, "AbsTol", 1e-12));
            expected = calculator.assembleTimeCourse(snapshot, history);

            actual = calculator.calculateTimeCourse( ...
                snapshot, 1.5, substrate, pools, times);
            endpoints = calculator.calculateTimeCourse( ...
                snapshot, 1.5, substrate, pools, [0, 10]);

            testCase.verifyEqual(actual, expected, AbsTol = 5e-6);
            testCase.verifyEqual(endpoints, expected(:, [1, end]), AbsTol = 5e-6);

        end

        function calculateEvaluatesSteadyStateNetwork(testCase)

            calculator = openmebius.mfa.EMUMDVCalculator();
            snapshot = EMUMDVCalculatorTest.createSnapshot();
            substrateEMU = [0.25, 0.75];

            actual = calculator.calculate(snapshot, 1, substrateEMU);
            expected = substrateEMU' / 2;

            testCase.verifyEqual(actual, expected, AbsTol = 1e-12);

        end

        function calculateDerivativeEvaluatesInstationaryNetwork(testCase)

            payload = EMUMDVCalculatorTest.createPayload();
            payload.globalCn = true(1, 1, 1);
            snapshot = openmebius.domain.model ...
                .EMUNetworkSnapshot(payload);
            calculator = openmebius.mfa.EMUMDVCalculator();

            actual = calculator.calculateDerivative( ...
                snapshot, [0.1; 0.2], 1, [0.25, 0.75], 2);

            testCase.verifyEqual( ...
                actual, [-0.025; -0.175], AbsTol = 1e-12);

        end

        function calculateTimeCourseIntegratesFirstOrderNetwork(testCase)

            payload = EMUMDVCalculatorTest.createPayload();
            payload.globalAn = -1;
            payload.globalBn = -1;
            payload.globalCn = true(1, 1, 1);
            snapshot = openmebius.domain.model ...
                .EMUNetworkSnapshot(payload);
            calculator = openmebius.mfa.EMUMDVCalculator();
            substrateEMU = [0.25, 0.75];
            timePoints = [0; 0.5; 1];

            actual = calculator.calculateTimeCourse( ...
                snapshot, 1, substrateEMU, 1, timePoints);
            expected = substrateEMU' * (1 - exp(-timePoints'));

            testCase.verifyEqual(actual, expected, AbsTol = 1e-3);

        end

        function assembleTimeCourseConvolvesEachTimePoint(testCase)

            snapshot = EMUMDVCalculatorTest.createConvolutionSnapshot();
            first = zeros(2, 3, 2);
            first(1, 1:2, 1) = [0.2, 0.8];
            first(2, 1:2, 1) = [0.5, 0.5];
            second = zeros(2, 3, 2);
            second(1, 1:2, 1) = [0.6, 0.4];
            second(2, 1:2, 1) = [0.25, 0.75];
            xnTimeCourse = [first(:)'; second(:)'];
            calculator = openmebius.mfa.EMUMDVCalculator();

            actual = calculator.assembleTimeCourse( ...
                snapshot, xnTimeCourse);

            testCase.verifyEqual( ...
                actual, ...
                [0.1, 0.15; 0.5, 0.55; 0.4, 0.3], ...
                AbsTol = 1e-12);

        end

        function substituteAnBnAppliesFluxEntries(testCase)

            payload = EMUMDVCalculatorTest.createPayload();
            payload.globalAnList = [1, 1, 1, 1, 0.5];
            payload.globalBnList = [1, 1, 1, 1, -0.25];
            snapshot = openmebius.domain.model ...
                .EMUNetworkSnapshot(payload);
            calculator = openmebius.mfa.EMUMDVCalculator();

            [an, bn] = calculator.substituteAnBn(snapshot, 4);

            testCase.verifyEqual(an, 4);
            testCase.verifyEqual(bn, 0);

        end

        function substituteCnAppliesPoolSizes(testCase)

            payload = EMUMDVCalculatorTest.createPayload();
            payload.globalCn = false(2, 2, 1);
            payload.globalCn(1, 1, 1) = true;
            payload.globalCn(2, 2, 1) = true;
            payload.globalCnDiag = zeros(2, 1);
            snapshot = openmebius.domain.model ...
                .EMUNetworkSnapshot(payload);
            calculator = openmebius.mfa.EMUMDVCalculator();

            actual = calculator.substituteCn(snapshot, [2; 4]);

            testCase.verifyEqual(actual, [0.5; 0.25]);

        end

        function substituteCnPreservesValidationIdentifiers(testCase)

            payload = EMUMDVCalculatorTest.createPayload();
            payload.globalCn = false(1, 2, 1);
            payload.globalCnDiag = zeros(1, 1);
            snapshot = openmebius.domain.model ...
                .EMUNetworkSnapshot(payload);
            calculator = openmebius.mfa.EMUMDVCalculator();

            testCase.verifyError( ...
                @() calculator.substituteCn(snapshot, 1), ...
                "OpenMebius2:MetabolicModel:PoolSizeDimensionMismatch");
            testCase.verifyError( ...
                @() calculator.substituteCn(snapshot, [1; 0]), ...
                "OpenMebius2:MetabolicModel:InvalidPoolSize");

        end

    end % methods (Test)

    methods (Static, Access = private)

        function snapshot = createCascadeSnapshot()

            % Size one has 3 -> (4 <-> 2) -> 1. Size two receives 3 * 1
            % by convolution. Row order deliberately differs from solve order.
            payload = EMUMDVCalculatorTest.createPayload();
            payload.tableEMUSizeInfo = table( ...
                [1; 2], [4; 1], [1; 1], ...
                VariableNames = ["EMUSize", "An", "Bn"]);
            payload.globalAn = zeros(4, 4, 2);
            payload.globalAn(:, :, 1) = [ ...
                -3, 3, 0, 0; 0, -2, 0, 2; 0, 0, -1, 0; 0, 0, 1, -1];
            payload.globalAn(1, 1, 2) = -0.5;
            payload.globalAnList = [ ...
                1, 1, 4, 2, 1; 1, 1, 4, 4, -1; 1, 1, 3, 1, 0];
            payload.globalBn = zeros(4, 1, 2);
            payload.globalBn(3, 1, 1) = -1;
            payload.globalBn(1, 1, 2) = -0.5;
            payload.globalCn = false(4, 4, 2);
            payload.globalCn(:, :, 1) = logical(eye(4));
            payload.globalCn(1, 2, 2) = true;
            payload.globalCnDiag = zeros(4, 2);
            payload.globalXn = zeros(4, 3, 2);
            payload.globalXn(:, 1, :) = 1;
            payload.globalYn = zeros(1, 3, 2);
            payload.globalYnList = [ ...
                1, 1, 0, 1, 1, 0; 2, 1, 0, 0, 1, 3; 2, 1, 1, 0, 1, 1];
            payload.globalMDVList = [ ...
                1, 0, 1, 1, 1; 1, 0, 4, 3, 1; 2, 0, 1, 5, 2];
            payload.globalMDVSize = 7;
            snapshot = openmebius.domain.model.EMUNetworkSnapshot(payload);

        end

        function snapshot = createSnapshot()

            snapshot = openmebius.domain.model.EMUNetworkSnapshot( ...
                EMUMDVCalculatorTest.createPayload());

        end

        function payload = createPayload()

            sizeInfo = table( ...
                1, 1, 1, ...
                VariableNames = ["EMUSize", "An", "Bn"]);
            payload = struct( ...
                "tableEMU", table(), ...
                "tableEMUReaction", table(), ...
                "tableEMUSizeInfo", sizeInfo, ...
                "globalAn", 2, ...
                "globalAnList", zeros(0, 5), ...
                "globalBn", 1, ...
                "globalBnList", zeros(0, 5), ...
                "globalCn", false(1, 1, 1), ...
                "globalCnDiag", 0, ...
                "globalXn", zeros(1, 2, 1), ...
                "globalYn", zeros(1, 2, 1), ...
                "globalYnList", [1, 1, 0, 1, 1, 0], ...
                "globalMDVList", [1, 0, 1, 1, 1], ...
                "globalMDVSize", 2);

        end

        function snapshot = createConvolutionSnapshot()

            sizeInfo = table( ...
                [1; 2], [2; 0], [0; 0], ...
                VariableNames = ["EMUSize", "An", "Bn"]);
            payload = struct( ...
                "tableEMU", table(), ...
                "tableEMUReaction", table(), ...
                "tableEMUSizeInfo", sizeInfo, ...
                "globalXn", zeros(2, 3, 2), ...
                "globalMDVList", ...
                [1, 0, 1, 1, 1; 1, 1, 2, 1, 2], ...
                "globalMDVSize", 3);
            snapshot = openmebius.domain.model ...
                .EMUNetworkSnapshot(payload);

        end

    end % methods (Static, Access = private)

end % classdef
