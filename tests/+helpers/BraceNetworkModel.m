classdef BraceNetworkModel
    % Two parallel inputs with a measured net efflux.
    properties
        Snapshot
    end
    methods
        function obj = BraceNetworkModel(options)
            arguments
                options.Convolution = false
                options.Singular = false
            end
            p.tableEMU = table();
            p.tableEMUReaction = table();
            p.tableEMUSizeInfo = table(1, 1, 2, VariableNames = ["EMUSize", "An", "Bn"]);
            p.globalAn = double(~options.Singular);
            p.globalBn = zeros(1, 2);
            p.globalBnList = [1 1 1 1 1; 1 2 1 2 1];
            p.globalXn = zeros(1, 2);
            p.globalYn = zeros(2, 2);
            p.globalYnList = [1 1 0 1 1 0; 1 2 0 1 2 0];
            p.globalMDVList = [1 0 1 1 1];
            p.globalMDVSize = 2;
            if options.Convolution
                p.globalMDVList(2, :) = [1 1 1 1 2];
                p.globalMDVSize = 3;
                p.globalAn = 0;
                p.globalAnList = [1 1 1 1 1; 1 2 1 1 1];
            end
            obj.Snapshot = openmebius.domain.model.EMUNetworkSnapshot(p);
        end

        function snapshot = getEMUNetworkSnapshot(obj)
            snapshot = obj.Snapshot;
        end

        function mdv = calculateMDV(obj, flux, substrate)
            calc = openmebius.mfa.EMUMDVCalculator();
            mdv = calc.calculate(obj.Snapshot, flux, substrate);
        end
    end
end
