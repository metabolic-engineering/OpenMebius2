<<<<<<< HEAD
classdef ExchangeNetworkModel < helpers.BetaNetworkModel
=======
classdef ExchangeNetworkModel < helpers.BraceNetworkModel
>>>>>>> feature/beta-solver
    % Pools X and Y, each with one input of rate 1, exchange through r1.
    % The labeling differs by 1/(1+2e) between them at exchange rate e.
    methods
        function obj = ExchangeNetworkModel()
            p.tableEMU = table();
            p.tableEMUReaction = table();
            p.tableEMUSizeInfo = table(1, 2, 2, VariableNames = ["EMUSize", "An", "Bn"]);
            p.globalAn = eye(2);
            p.globalAnList = [1 2 1 1 1; 1 2 1 2 -1; 1 1 2 2 1; 1 1 2 1 -1];
            p.globalBn = eye(2);
            p.globalXn = zeros(2);
            p.globalYn = zeros(2);
            p.globalYnList = [1 1 0 1 1 0; 1 2 0 1 2 0];
            p.globalMDVList = [1 0 1 1 1; 1 0 2 3 1];
            p.globalMDVSize = 4;
            obj.Snapshot = openmebius.domain.model.EMUNetworkSnapshot(p);
        end

        function pairs = getIdxRev(~)
            pairs = [1 2];
        end

        function reactions = getModelTableRev(~)
            reactions = table(["X <=> Y"; "X <=> Y"], VariableNames = "Reaction", ...
                RowNames = ["r1", "r1_rev"]);
        end
    end
end
