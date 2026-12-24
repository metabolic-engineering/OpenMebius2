classdef InstationaryNetworkModel < helpers.BetaNetworkModel
    methods
        function obj = InstationaryNetworkModel()
            obj@helpers.BetaNetworkModel(Convolution=true);
        end

        function S = getS(~)
            S = array2table([1 1;1 0],VariableNames=["a","b"],RowNames=["sum","a"]);
        end

        function types = getSType(~)
            types = ["balance";"independent"];
        end

        function names = getMetaboliteTableMetabolite(~)
            names = "x";
        end
    end
end
